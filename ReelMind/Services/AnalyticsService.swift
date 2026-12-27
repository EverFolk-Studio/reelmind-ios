import Foundation
import OSLog

public enum AnalyticsEvent: String, Sendable {
    case reelIngested = "reel_ingested"
    case reelIngestFailed = "reel_ingest_failed"
    case promptSaved = "prompt_saved"
    case promptTranslated = "prompt_translated"
    case askAIQueried = "ask_ai_queried"
    case vaultExported = "vault_exported"
    case reviewRequested = "review_requested"

    // Funnel events (privacy-respecting, anonymous local counts only).
    case ingestStarted = "ingest_started"
    case ingestSucceeded = "ingest_succeeded"
    case ingestFailed = "ingest_failed"
    case askVaultUsed = "ask_vault_used"
    case paywallViewed = "paywall_viewed"
}

public protocol AnalyticsProvider: Sendable {
    func track(event: AnalyticsEvent, metadata: [String: String])
}

public final class OSLogAnalyticsProvider: AnalyticsProvider {
    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "analytics")

    public init() {}

    public func track(event: AnalyticsEvent, metadata: [String: String]) {
        // Only log the event name and metadata key names; never values or PII.
        let metaKeys = metadata.keys.sorted().joined(separator: ", ")
        logger.log("\(event.rawValue) [metadata_keys: \(metaKeys)]")
    }
}

public final class AnalyticsService: Sendable {
    public static let shared = AnalyticsService()

    /// UserDefaults key backing the local analytics opt-out toggle.
    public static let enabledDefaultsKey = "reelmind_analytics_enabled"

    /// Metadata keys allowed to leave the call site. Anything else is dropped.
    public static let allowedMetadataKeys: Set<String> = [
        "surface",
        "mode",
        "outcome",
        "reason",
        "trigger"
    ]

    private static let maxMetadataValueLength = 64
    private static let allowedValueCharacters = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "_-."))

    private let provider: any AnalyticsProvider
    /// `UserDefaults` is documented thread-safe; opt-out reads may happen off the main actor.
    nonisolated(unsafe) private let userDefaults: UserDefaults

    /// Injectable initializer for testing — defaults to OSLogAnalyticsProvider.
    public init(
        provider: any AnalyticsProvider = OSLogAnalyticsProvider(),
        userDefaults: UserDefaults = .appGroup
    ) {
        self.provider = provider
        self.userDefaults = userDefaults
    }

    /// Local analytics are enabled by default and can be disabled by the user
    /// from Settings > Data & Privacy. No data ever leaves the device.
    public var isEnabled: Bool {
        guard userDefaults.object(forKey: Self.enabledDefaultsKey) != nil else { return true }
        return userDefaults.bool(forKey: Self.enabledDefaultsKey)
    }

    public func track(_ event: AnalyticsEvent, metadata: [String: String] = [:]) {
        guard isEnabled else { return }
        provider.track(event: event, metadata: Self.sanitizedMetadata(metadata))
    }

    /// Allowlists metadata keys and rejects values that could carry PII
    /// (URLs, emails, titles, free-form text).
    public static func sanitizedMetadata(_ metadata: [String: String]) -> [String: String] {
        var sanitized: [String: String] = [:]
        for (key, rawValue) in metadata where allowedMetadataKeys.contains(key) {
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= maxMetadataValueLength else { continue }
            guard value.unicodeScalars.allSatisfy({ allowedValueCharacters.contains($0) }) else { continue }
            sanitized[key] = value
        }
        return sanitized
    }
}
