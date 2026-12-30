import Foundation

// MARK: - AI Engine (Local BYOK / Server verification)

extension SettingsViewModel {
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
                statusMessage = Locale.current.language.languageCode?.identifier == "es" ? "Activa ReelMind Cloud en Ajustes para usar el análisis con IA." : "Enable ReelMind Cloud in Settings to use AI analysis."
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
}
