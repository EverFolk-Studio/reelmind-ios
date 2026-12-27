import Foundation
import Observation
import AuthenticationServices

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

    public enum OAuthProvider: String, CaseIterable, Identifiable {
        case apple = "apple"
        case google = "google"
        case github = "github"

        public var id: String { rawValue }
    }

    public func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        isOAuthLoading = true
        defer { isOAuthLoading = false }

        switch result {
        case .success(let authorization):
            if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
                do {
                    let success = try await OAuthService.signInWithApple(credential: appleIDCredential)
                    if !success {
                        serverStatusMessage = "Error en la autenticación con Apple."
                    }
                } catch {
                    serverStatusMessage = "Error en Sign in with Apple: \(error.localizedDescription)"
                }
            } else {
                serverStatusMessage = "Credenciales de Apple no disponibles."
            }
        case .failure(let error):
            serverStatusMessage = "Error en la sesión de Apple: \(error.localizedDescription)"
        }
    }

    public func signInWithOAuth(provider: String) async {
        isOAuthLoading = true
        defer { isOAuthLoading = false }

        do {
            let success = try await OAuthService.signInWithWebOAuth(provider: provider)
            if !success {
                serverStatusMessage = "No se completó la autenticación con \(provider)."
            }
        } catch {
            serverStatusMessage = "Error en OAuth \(provider): \(error.localizedDescription)"
        }
    }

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

    public init() {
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
        self.serverURL = savedURL

        let savedToken = KeychainService.shared.get(key: "reelmind_api_token") ?? ""
        self.apiToken = savedToken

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

        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(trimmedURL, forKey: "reelmind_server_url")
        // Do not store a raw short PIN in the Bearer token Keychain slot; only persist full tokens or explicit clear.
        if trimmedToken.isEmpty || trimmedToken.count >= 20 || trimmedToken.contains(".") {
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

        statusMessage = "Settings saved securely."
    }

    public func testServerConnection() async {
        isTestingServer = true
        serverConnectionSuccess = nil
        serverStatusMessage = nil

        defer { isTestingServer = false }

        saveSettings()

        do {
            let trimmedPin = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPin.isEmpty {
                _ = try await APIClient.shared.loginWithPIN(pin: trimmedPin)
            }
            let status = try await APIClient.shared.checkAuthStatus()
            if status.authRequired && !status.isAuthenticated {
                serverConnectionSuccess = false
                serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                    ? "PIN incorrecto o sesión no autorizada."
                    : "Incorrect PIN or unauthorized session."
            } else {
                serverConnectionSuccess = true
                serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                    ? "¡Conectado al servidor ReelMind con éxito!"
                    : "Connected to ReelMind server successfully!"
            }
        } catch {
            serverConnectionSuccess = false
            serverStatusMessage = "Error del servidor: \(error.localizedDescription)"
        }
    }

    public func registerAccount() async {
        isRegistering = true
        serverConnectionSuccess = nil
        serverStatusMessage = nil
        defer { isRegistering = false }

        let cleanUser = registerUsername.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanPin = registerPIN.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanUser.isEmpty else {
            serverConnectionSuccess = false
            serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                ? "Por favor, introduce un nombre de usuario."
                : "Please enter a username."
            return
        }

        guard cleanPin.count >= 8 else {
            serverConnectionSuccess = false
            serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                ? "La contraseña o PIN debe tener al menos 8 caracteres."
                : "The password/PIN must be at least 8 characters."
            return
        }

        guard acceptedTerms else {
            serverConnectionSuccess = false
            serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                ? "Debes aceptar los Términos de Servicio y la Política de Privacidad."
                : "You must accept the Terms of Service and Privacy Policy."
            return
        }

        saveSettings()

        do {
            let success = try await APIClient.shared.registerUser(username: cleanUser, pin: cleanPin, acceptedTerms: acceptedTerms)
            if success {
                serverConnectionSuccess = true
                serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                    ? "¡Cuenta @\(cleanUser) registrada y conectada con éxito!"
                    : "Account @\(cleanUser) registered and connected successfully!"
                authMode = 0
                registerUsername = ""
                registerPIN = ""
                acceptedTerms = false
            }
        } catch {
            serverConnectionSuccess = false
            serverStatusMessage = "Error: \(error.localizedDescription)"
        }
    }

    public func testConnection() async {
        if useServerMode {
            isTesting = true
            connectionSuccess = nil
            statusMessage = nil
            defer { isTesting = false }

            await testServerConnection()
            self.connectionSuccess = serverConnectionSuccess
            self.statusMessage = serverStatusMessage
        } else {
            saveSettings()
            isTesting = true
            connectionSuccess = nil
            statusMessage = nil

            defer {
                isTesting = false
            }

            // Test local Gemini API Key
            guard !geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                connectionSuccess = false
                statusMessage = "Please enter your Gemini API Key first."
                return
            }

            do {
                try await GeminiService.shared.testApiKey()
                connectionSuccess = true
                statusMessage = Locale.current.language.languageCode?.identifier == "es"
                    ? "¡Motor Gemini verificado y listo!"
                    : "Gemini AI Engine verified and ready!"
            } catch {
                connectionSuccess = false
                statusMessage = "Gemini Error: \(error.localizedDescription)"
            }
        }
    }

    public func prepareExport() async {
        self.exportedMarkdown = await LocalVaultService.shared.exportVaultAsMarkdown()
        self.showExportSheet = true
    }

    public func prepareFullBackup() async {
        backupStatusMessage = nil
        backupSuccess = nil
        saveSettings()

        let settings = LocalVaultService.BackupSettings(
            useServerMode: useServerMode,
            serverURL: serverURL,
            geminiModel: geminiModel,
            biometricEnabled: AppLockService.shared.isBiometricEnabled,
            geminiApiKey: geminiApiKey.isEmpty ? nil : geminiApiKey,
            apiToken: apiToken.isEmpty ? nil : apiToken
        )

        do {
            let data = try await LocalVaultService.shared.exportFullBackupData(settings: settings)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HHmm"
            let filename = "ReelMind_Backup_\(formatter.string(from: Date())).json"
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: tempURL, options: [.atomic])
            self.backupFileURL = tempURL
            self.showBackupShareSheet = true
            self.backupSuccess = true
            self.backupStatusMessage = "Backup JSON generado listo para guardar."
        } catch {
            self.backupSuccess = false
            self.backupStatusMessage = "Error al exportar backup: \(error.localizedDescription)"
        }
    }

    public func importFullBackup(from url: URL) async {
        backupStatusMessage = nil
        backupSuccess = nil

        let needsScope = url.startAccessingSecurityScopedResource()
        defer {
            if needsScope { url.stopAccessingSecurityScopedResource() }
        }

        do {
            let data = try Data(contentsOf: url)
            let backup = try await LocalVaultService.shared.importFullBackupData(data)

            self.useServerMode = backup.settings.useServerMode
            self.serverURL = backup.settings.serverURL
            self.geminiModel = backup.settings.geminiModel
            self.geminiApiKey = backup.settings.geminiApiKey ?? ""
            self.apiToken = backup.settings.apiToken ?? ""
            AppLockService.shared.isBiometricEnabled = backup.settings.biometricEnabled
            saveSettings()

            self.backupSuccess = true
            self.backupStatusMessage = "Backup restaurado: \(backup.reels.count) reels, \(backup.folders.count) carpetas, \(backup.prompts.count) prompts y ajustes."
        } catch {
            self.backupSuccess = false
            self.backupStatusMessage = "Error al importar backup: \(error.localizedDescription)"
        }
    }

    public func syncICloudNow() async {
        isSyncingICloud = true
        await CloudKitSyncService.shared.setSyncEnabled(iCloudSyncEnabled)
        let status = await CloudKitSyncService.shared.syncNow()
        iCloudSyncStatusText = status.displayText
        isSyncingICloud = false
    }

    public func refreshNotificationStatus() async {
        let service = NotificationService.shared
        self.notificationsEnabled = await service.isAuthorized()
    }

    public func requestNotificationPermission() async {
        let service = NotificationService.shared
        self.notificationsEnabled = await service.requestAuthorizationIfNeeded()
    }

    public func restoreSampleVault() async {
        await LocalVaultService.shared.restoreSampleReels()
        statusMessage = "Sample reels restored to vault."
    }

    public func deleteAccountAndData() async {
        do {
            try await VaultRepository.shared.purgeAllData()
        } catch {
            serverConnectionSuccess = false
            serverStatusMessage = "Error eliminando cuenta en servidor: \(error.localizedDescription)"
            return
        }
        AppLockService.shared.isBiometricEnabled = false
        AppLockService.shared.isLocked = false
        apiToken = ""
        geminiApiKey = ""
        serverURL = ""
        useServerMode = false
        acceptedTerms = false
        statusMessage = "Cuenta y datos locales eliminados permanentemente."
    }
}