import Foundation
import AuthenticationServices

// MARK: - Cloud Account (Self-Hosted Server + OAuth + Registration)

extension SettingsViewModel {
    public func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        isOAuthLoading = true
        defer { isOAuthLoading = false }

        switch result {
        case .success(let authorization):
            if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
                do {
                    let success = try await OAuthService.signInWithApple(credential: appleIDCredential)
                    if success {
                        serverConnectionSuccess = true
                        serverStatusMessage = "¡Conectado con Apple con éxito!"
                    } else {
                        serverConnectionSuccess = false
                        serverStatusMessage = "Error en la autenticación con Apple."
                    }
                } catch {
                    serverConnectionSuccess = false
                    serverStatusMessage = "Error en Sign in with Apple: \(error.localizedDescription)"
                }
            } else {
                serverConnectionSuccess = false
                serverStatusMessage = "Credenciales de Apple no disponibles."
            }
        case .failure(let error):
            serverConnectionSuccess = false
            serverStatusMessage = "Error en la sesión de Apple: \(error.localizedDescription)"
        }
    }

    public func signInWithOAuth(
        provider: String,
        authenticate: ((URL, String) async throws -> URL)? = nil
    ) async {
        isOAuthLoading = true
        defer { isOAuthLoading = false }

        do {
            let success = try await OAuthService.signInWithWebOAuth(provider: provider, authenticate: authenticate)
            if success {
                serverConnectionSuccess = true
                serverStatusMessage = "¡Conectado con \(provider.capitalized) con éxito!"
            } else {
                serverConnectionSuccess = false
                serverStatusMessage = "No se completó la autenticación con \(provider)."
            }
        } catch {
            serverConnectionSuccess = false
            serverStatusMessage = "Error en OAuth \(provider): \(error.localizedDescription)"
        }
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
}
