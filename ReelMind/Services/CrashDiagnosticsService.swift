import Foundation
import MetricKit
import OSLog

/// MetricKit subscriber that logs privacy-safe metric and diagnostic summaries
/// through `os.Logger` and, when the user runs in Server Mode with a configured
/// server URL, performs a non-blocking `/api/health` reachability check.
public final class CrashDiagnosticsService: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    public static let shared = CrashDiagnosticsService()

    public private(set) var isStarted = false

    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "Diagnostics")

    private override init() {}

    public func start() {
        guard !isStarted else { return }
        isStarted = true
#if !APP_EXTENSION
        MXMetricManager.shared.add(self)
#endif
    }

    // MARK: - Server Mode / Health Check

    /// Returns `true` only when Server Mode is enabled and a non-empty server URL is configured.
    nonisolated public static func shouldCheckServerHealth(defaults: UserDefaults = .appGroup) -> Bool {
        guard defaults.bool(forKey: "reelmind_use_server_mode") else { return false }
        let url = (defaults.string(forKey: "reelmind_server_url") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !url.isEmpty
    }

    /// Runs an optional `/api/health` check on a background task. Never blocks the UI
    /// and never sends crash details, diagnostics, tokens, or PII to the server.
    public func checkServerHealthIfConfigured() {
        guard Self.shouldCheckServerHealth() else { return }
        let logger = self.logger
        Task.detached(priority: .utility) {
            do {
                try await APIClient.shared.checkHealth()
                logger.info("Post-diagnostic server health check succeeded.")
            } catch {
                // Do not log the underlying error description: server responses may echo request details.
                logger.warning("Post-diagnostic server health check failed.")
            }
        }
    }

    // MARK: - MXMetricManagerSubscriber

    public func didReceive(_ payloads: [MXMetricPayload]) {
        guard !payloads.isEmpty else {
            logger.debug("MetricKit delivered an empty metrics batch.")
            return
        }

        var versions: Set<String> = []
        for payload in payloads {
            versions.insert(payload.latestApplicationVersion)
        }

        // Only aggregate counts and app versions: no raw payload dumps, which may contain PII.
        logger.info(
            "MetricKit metrics received: payloads=\(payloads.count, privacy: .public), appVersions=\(versions.sorted().joined(separator: ","), privacy: .public)"
        )
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard !payloads.isEmpty else {
            logger.debug("MetricKit delivered an empty diagnostics batch.")
            return
        }

        var crashCount = 0
        var hangCount = 0
        var diskWriteCount = 0
        var cpuExceptionCount = 0

        for payload in payloads {
            crashCount += payload.crashDiagnostics?.count ?? 0
            hangCount += payload.hangDiagnostics?.count ?? 0
            diskWriteCount += payload.diskWriteExceptionDiagnostics?.count ?? 0
            cpuExceptionCount += payload.cpuExceptionDiagnostics?.count ?? 0
        }

        let total = crashCount + hangCount + diskWriteCount + cpuExceptionCount
        logger.error(
            "MetricKit diagnostics received: payloads=\(payloads.count, privacy: .public), crashes=\(crashCount, privacy: .public), hangs=\(hangCount, privacy: .public), diskWrites=\(diskWriteCount, privacy: .public), cpuExceptions=\(cpuExceptionCount, privacy: .public), total=\(total, privacy: .public)"
        )

        if total > 0 {
            SecurityAuditLogger.shared.log(
                event: "CrashDiagnostics: \(crashCount) crashes, \(hangCount) hangs, \(diskWriteCount) disk-write events, \(cpuExceptionCount) CPU exceptions (total: \(total))",
                severity: .critical
            )
            checkServerHealthIfConfigured()
        }
    }
}
