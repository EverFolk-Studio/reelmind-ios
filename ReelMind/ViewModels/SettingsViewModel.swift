import Foundation
import Observation
import AuthenticationServices

/// Shared coordinator for the Settings screen.
///
/// Core state and persistence live here; domain-specific actions are organized
/// into focused extensions under `ViewModels/Settings/` and rendered by the
/// section views under `Views/Settings/Sections/`.
@Observable
@MainActor
public final class SettingsViewModel {
    // Local / App Store AI Engine
    public var geminiApiKey: String = ""
    public var geminiModel: String = "gemini-3.5-flash-lite"

    // Optional Homelab / Server Mode
    public var useServerMode: Bool = false
    public var serverURL: String = ""
    public var apiToken: String = ""

    // iCloud / CloudSync
    public var iCloudSyncEnabled: Bool = true // default true, synced in loadSettings/saveSettings
    public var iCloudSyncStatusText: String = "Desactivada"
    public var isSyncingICloud: Bool = false

    // Push Notifications
    public var notificationsEnabled: Bool = false

    // ReelMind Cloud Subscription
    public var showCloudSubscriptionSheet: Bool = false

    // OAuth
    public var isOAuthLoading: Bool = false

    // Server Session
    public var isServerAuthenticated: Bool = false
    public var authenticatedUsername: String? = nil
    public var authenticatedProvider: String? = nil
    public var isServerAdmin: Bool = false

    public enum OAuthProvider: String, CaseIterable, Identifiable {
        case apple = "apple"
        case google = "google"
        case github = "github"

        public var id: String { rawValue }
    }

    // Connection test state
    public var isTesting: Bool = false
    public var connectionSuccess: Bool? = nil
    public var statusMessage: String? = nil

    public var isTestingServer: Bool = false
    public var serverConnectionSuccess: Bool? = nil
    public var serverStatusMessage: String? = nil

    // User Self-Registration
    public var authMode: Int = 0 // 0 = Iniciar Sesión con PIN, 1 = Crear Cuenta
    public var registerUsername: String = ""
    public var registerPIN: String = ""
    public var acceptedTerms: Bool = false
    public var isRegistering: Bool = false

    // Vault Management
    public var exportedMarkdown: String = ""
    public var showExportSheet: Bool = false
    public var backupFileURL: URL? = nil
    public var showBackupShareSheet: Bool = false
    public var showBackupImporter: Bool = false
    public var backupStatusMessage: String? = nil
    public var backupSuccess: Bool? = nil
    public var showRestoreConfirmation: Bool = false
    public var showDeleteAccountConfirmation: Bool = false
    public var latestAutoBackupDate: Date? = nil
    public var showRestoreAutoBackupConfirmation: Bool = false

    let analyticsService: AnalyticsService
    let reviewPromptService: ReviewPromptService

    public init(
        analyticsService: AnalyticsService? = nil,
        reviewPromptService: ReviewPromptService? = nil
    ) {
        self.analyticsService = analyticsService ?? .shared
        self.reviewPromptService = reviewPromptService ?? .shared
        loadSettings()
    }

    public func loadSettings() {
        UserDefaults.migrateSharedKeysIfNeeded()
        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: "gemini_api_key")

        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: "reelmind_api_token")

        let defaults = UserDefaults.appGroup
        self.geminiApiKey = KeychainService.shared.get(key: "gemini_api_key") ?? ""
        var savedModel = defaults.string(forKey: "gemini_model") ?? "gemini-3.5-flash-lite"
        if savedModel.contains("2.5") {
            savedModel = "gemini-3.5-flash-lite"
            defaults.set(savedModel, forKey: "gemini_model")
        }
        self.geminiModel = savedModel

        if defaults.object(forKey: "reelmind_use_server_mode") != nil {
            self.useServerMode = defaults.bool(forKey: "reelmind_use_server_mode")
        } else {
            self.useServerMode = false
            defaults.set(false, forKey: "reelmind_use_server_mode")
        }

        let savedURL = defaults.string(forKey: "reelmind_server_url") ?? ""
        self.serverURL = Self.normalizedServerURLScheme(savedURL)

        let savedToken = (KeychainService.shared.get(key: "reelmind_api_token") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedTokenIsJWT = savedToken.count >= 20 || savedToken.contains(".")
        if savedTokenIsJWT {
            self.apiToken = ""
            self.isServerAuthenticated = true
        } else {
            self.apiToken = savedToken
        }
        self.authenticatedProvider = defaults.string(forKey: "reelmind_auth_provider")

        if defaults.object(forKey: "reelmind_icloud_sync_enabled") != nil {
            self.iCloudSyncEnabled = defaults.bool(forKey: "reelmind_icloud_sync_enabled")
        } else {
            self.iCloudSyncEnabled = true
            defaults.set(true, forKey: "reelmind_icloud_sync_enabled")
        }
        self.iCloudSyncStatusText = self.iCloudSyncEnabled ? "Listo para sincronizar" : "Desactivada"
    }

    public func saveSettings() {
        let defaults = UserDefaults.appGroup
        let trimmedKey = geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainService.shared.save(key: "gemini_api_key", value: trimmedKey)
        UserDefaults.standard.removeObject(forKey: "gemini_api_key")
        defaults.removeObject(forKey: "gemini_api_key")

        defaults.set(geminiModel, forKey: "gemini_model")
        defaults.set(useServerMode, forKey: "reelmind_use_server_mode")

        normalizeServerURLScheme()
        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(trimmedURL, forKey: "reelmind_server_url")
        // Never wipe the stored JWT when the visual PIN field is empty.
        // Only persist values that look like full tokens; explicit clears happen in logoutServerSession().
        if !trimmedToken.isEmpty && (trimmedToken.count >= 20 || trimmedToken.contains(".")) {
            KeychainService.shared.save(key: "reelmind_api_token", value: trimmedToken)
        }
        UserDefaults.standard.removeObject(forKey: "reelmind_api_token")
        defaults.removeObject(forKey: "reelmind_api_token")

        // Persist iCloud sync flag
        defaults.set(iCloudSyncEnabled, forKey: "reelmind_icloud_sync_enabled")
        Task {
            await CloudKitSyncService.shared.setSyncEnabled(iCloudSyncEnabled)
        }
        // Ensure the flag defaults to true on first launch
        if !defaults.dictionaryRepresentation().keys.contains("reelmind_icloud_sync_enabled") {
            defaults.set(true, forKey: "reelmind_icloud_sync_enabled")
        }

        connectionSuccess = true
        statusMessage = "Ajustes guardados de forma segura."
    }

    /// Normalizes only the URL scheme (`Http://` / `Https://` in any capitalization)
    /// to lowercase while preserving the rest of the URL untouched.
    public static func normalizedServerURLScheme(_ raw: String) -> String {
        let leadingWhitespace = raw.prefix(while: { $0.isWhitespace })
        let rest = raw.dropFirst(leadingWhitespace.count)
        let lowercasedScheme = rest.lowercased()
        let scheme: String
        let schemeLength: Int
        if lowercasedScheme.hasPrefix("https://") {
            scheme = "https://"
            schemeLength = 8
        } else if lowercasedScheme.hasPrefix("http://") {
            scheme = "http://"
            schemeLength = 7
        } else {
            return raw
        }
        return String(leadingWhitespace) + scheme + rest.dropFirst(schemeLength)
    }

    /// Applies `normalizedServerURLScheme(_:)` to the current `serverURL`.
    public func normalizeServerURLScheme() {
        let normalized = Self.normalizedServerURLScheme(serverURL)
        if normalized != serverURL {
            serverURL = normalized
        }
    }
}
