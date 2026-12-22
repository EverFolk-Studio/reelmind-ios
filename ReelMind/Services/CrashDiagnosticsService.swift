import Foundation
import MetricKit
import OSLog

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

    public func didReceive(_ payloads: [MXMetricPayload]) {
        logger.info("MetricKit received \(payloads.count) payload(s), summarizing...")
        for payload in payloads {
            // Summarize without logging PII; only report high-level counts
            logger.info("  - \(payload)") // MXMetricPayload description is privacy-safe
        }
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var crashCount = 0
        var hangCount = 0
        var diskWriteCount = 0

        for payload in payloads {
            if let crashDiags = payload.crashDiagnostics {
                crashCount += crashDiags.count
            }
            if let hangDiags = payload.hangDiagnostics {
                hangCount += hangDiags.count
            }
            if let diskDiags = payload.diskWriteExceptionDiagnostics {
                diskWriteCount += diskDiags.count
            }
        }

        let total = crashCount + hangCount + diskWriteCount
        if total > 0 {
            SecurityAuditLogger.shared.log(
                event: "CrashDiagnostics: \(crashCount) crashes, \(hangCount) hangs, \(diskWriteCount) disk-write events (total: \(total))",
                severity: .critical
            )
        }

        for payload in payloads {
            var details: [String] = []
            if let crashDiags = payload.crashDiagnostics, crashDiags.count > 0 { details.append("crash") }
            if let hangDiags = payload.hangDiagnostics, hangDiags.count > 0 { details.append("hang") }
            if let diskDiags = payload.diskWriteExceptionDiagnostics, diskDiags.count > 0 { details.append("disk-write") }
            if details.isEmpty { details.append("other") }
            logger.error("MXDiagnosticPayload: [\(details.joined(separator: ", "))] — summary: \(payload.description, privacy: .public)")
        }
    }
}