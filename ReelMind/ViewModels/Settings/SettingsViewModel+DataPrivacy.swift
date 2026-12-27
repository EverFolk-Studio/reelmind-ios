import Foundation

// MARK: - Data, Backups, Export & Account Deletion

extension SettingsViewModel {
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
