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
                        storeAuthenticatedProvider("apple")
                        await refreshServerSession()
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
                storeAuthenticatedProvider(provider.lowercased())
                await refreshServerSession()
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
            let isRealPIN = !trimmedPin.isEmpty && trimmedPin.count < 20 && !trimmedPin.contains(".")
            if isRealPIN {
                let loggedIn = try await APIClient.shared.loginWithPIN(pin: trimmedPin)
                if loggedIn {
                    storeAuthenticatedProvider("pin")
                    apiToken = ""
                    await refreshServerSession()
                }
            }
            let status = try await APIClient.shared.checkAuthStatus()
            if status.authRequired && !status.isAuthenticated {
                serverConnectionSuccess = false
                serverStatusMessage = Locale.current.language.languageCode?.identifier == "es"
                    ? "PIN incorrecto o sesión no autorizada."
                    : "Incorrect PIN or unauthorized session."
            } else {
                if status.isAuthenticated && authenticatedProvider == nil {
                    storeAuthenticatedProvider("pin")
                }
                await refreshServerSession()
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
                storeAuthenticatedProvider("pin")
                await refreshServerSession()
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

    // MARK: - Server Session

    /// Stores the provider that authenticated the current server session.
    func storeAuthenticatedProvider(_ provider: String) {
        let normalized = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        authenticatedProvider = normalized
        UserDefaults.appGroup.set(normalized, forKey: "reelmind_auth_provider")
    }

    /// Refreshes the server session state from `GET /api/auth/status` when
    /// server mode is enabled and a token is available.
    public func refreshServerSession() async {
        guard useServerMode else { return }

        let keychainToken = (KeychainService.shared.get(key: "reelmind_api_token") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let localToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = keychainToken.isEmpty ? localToken : keychainToken

        guard !token.isEmpty else {
            isServerAuthenticated = false
            authenticatedUsername = nil
            authenticatedProvider = nil
            isServerAdmin = false
            UserDefaults.appGroup.removeObject(forKey: "reelmind_auth_provider")
            return
        }

        if keychainToken.isEmpty && !localToken.isEmpty {
            apiToken = localToken
        }

        do {
            let status = try await APIClient.shared.checkAuthStatus()
            isServerAuthenticated = status.isAuthenticated
            if status.isAuthenticated {
                authenticatedUsername = status.username
                isServerAdmin = status.isAdmin
            } else {
                authenticatedUsername = nil
                authenticatedProvider = nil
                isServerAdmin = false
                UserDefaults.appGroup.removeObject(forKey: "reelmind_auth_provider")
            }
        } catch {
            // Offline or unreachable server: preserve the current local state.
        }
    }

    /// Logs out from the ReelMind server, clears local credentials and state,
    /// and reports success even if the server cannot be reached.
    public func logoutServerSession() async {
        await APIClient.shared.logout()
        KeychainService.shared.delete(key: "reelmind_api_token")
        apiToken = ""
        authenticatedUsername = nil
        authenticatedProvider = nil
        isServerAuthenticated = false
        isServerAdmin = false
        UserDefaults.appGroup.removeObject(forKey: "reelmind_auth_provider")
        UserDefaults.standard.removeObject(forKey: "reelmind_auth_provider")
        serverConnectionSuccess = true
        serverStatusMessage = "Sesión cerrada."
    }
}
