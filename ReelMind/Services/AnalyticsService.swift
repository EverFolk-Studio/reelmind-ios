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
}

public protocol AnalyticsProvider: Sendable {
    func track(event: AnalyticsEvent, metadata: [String: String])
}

public final class OSLogAnalyticsProvider: AnalyticsProvider {
    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "analytics")

    public init() {}

    public func track(event: AnalyticsEvent, metadata: [String: String]) {
        let metaKeys = metadata.isEmpty ? "" : metadata.keys.joined(separator: ", ")
        logger.log("\(event.rawValue) [metadata_keys: \(metaKeys)]")
    }
}

public final class AnalyticsService: Sendable {
    public static let shared = AnalyticsService()

    private let provider: any AnalyticsProvider

    /// Injectable initializer for testing — defaults to OSLogAnalyticsProvider.
    public init(provider: any AnalyticsProvider = OSLogAnalyticsProvider()) {
        self.provider = provider
    }

    public func track(_ event: AnalyticsEvent, metadata: [String: String] = [:]) {
        provider.track(event: event, metadata: metadata)
    }
}