import Foundation

// MARK: - Data, Backups, Export & Account Deletion

extension SettingsViewModel {
    public func prepareExport() async {
        let markdown = await LocalVaultService.shared.exportVaultAsMarkdown()
        guard !markdown.isEmpty else { return }
        self.exportedMarkdown = markdown
        self.showExportSheet = true
        analyticsService.track(.vaultExported, metadata: ["surface": "markdown"])
        reviewPromptService.recordPositiveMilestone()
    }

    public func prepareFullBackup() async {
        backupStatusMessage = nil
        backupSuccess = nil
        saveSettings()

        // JSON backups never contain credentials; API keys and tokens stay in the Keychain.
        let settings = LocalVaultService.BackupSettings(
            useServerMode: useServerMode,
            serverURL: serverURL,
            geminiModel: geminiModel,
            biometricEnabled: AppLockService.shared.isBiometricEnabled,
            geminiApiKey: nil,
            apiToken: nil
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
            // Backups never carry credentials, so keep any existing Keychain secrets intact.
            if let restoredKey = backup.settings.geminiApiKey, !restoredKey.isEmpty {
                self.geminiApiKey = restoredKey
            }
            if let restoredToken = backup.settings.apiToken, !restoredToken.isEmpty {
                self.apiToken = restoredToken
            }
            AppLockService.shared.isBiometricEnabled = backup.settings.biometricEnabled
            saveSettings()

            self.backupSuccess = true
            self.backupStatusMessage = "Backup restaurado: \(backup.reels.count) reels, \(backup.folders.count) carpetas, \(backup.prompts.count) prompts y ajustes."
        } catch {
            self.backupSuccess = false
            self.backupStatusMessage = "Error al importar backup: \(error.localizedDescription)"
        }
    }

    public func restoreSampleVault() async {
        await LocalVaultService.shared.restoreSampleReels()
        statusMessage = "Sample reels restored to vault."
    }

    // MARK: - Automatic Rotating Local Backups

    public func refreshLatestAutoBackupDate() async {
        latestAutoBackupDate = await LocalVaultService.shared.latestAutoBackupDate()
    }

    public func restoreLatestAutoBackup() async {
        backupStatusMessage = nil
        backupSuccess = nil

        do {
            let backup = try await LocalVaultService.shared.restoreLatestAutoBackup()
            self.useServerMode = backup.settings.useServerMode
            self.serverURL = backup.settings.serverURL
            self.geminiModel = backup.settings.geminiModel
            // Automatic backups never carry credentials; keep existing Keychain secrets intact.
            AppLockService.shared.isBiometricEnabled = backup.settings.biometricEnabled
            saveSettings()

            self.backupSuccess = true
            self.backupStatusMessage = "Copia automática restaurada: \(backup.reels.count) reels, \(backup.folders.count) carpetas y \(backup.prompts.count) prompts."
            await refreshLatestAutoBackupDate()
        } catch {
            self.backupSuccess = false
            self.backupStatusMessage = "Error al restaurar copia automática: \(error.localizedDescription)"
        }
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

    /// Clears URLSession caches and temporary backup files without touching vault data.
    public func clearTemporaryCaches() {
        URLCache.shared.removeAllCachedResponses()

        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory
        if let contents = try? fileManager.contentsOfDirectory(at: tempDirectory, includingPropertiesForKeys: nil) {
            for url in contents where url.lastPathComponent.hasPrefix("ReelMind_Backup_") {
                try? fileManager.removeItem(at: url)
            }
        }
        backupFileURL = nil
    }
}
