import Foundation
import AuthenticationServices

// MARK: - OAuth Callback Parsing (Pure helper, testable without ASAuthorization)

public extension URL {
    /// Extracts OAuth `token` or `error` from query items of a `reelmind://oauth-callback?...` URL.
    /// Requires an exact callback scheme (`reelmind`, case-insensitive) and host (`oauth-callback`).
    /// When `expectedState` is provided and the callback carries a `state` value, it must match.
    /// Returns `.success(tokenString)` or `.failure(OAuthError.message)`.
    func oauthCallbackResult(expectedState: String? = nil) -> Result<String, OAuthError> {
        guard let components = URLComponents(url: self, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), scheme == "reelmind",
              let host = components.host?.lowercased(), host == "oauth-callback" else {
            return .failure(.invalidCallback)
        }

        guard let items = components.queryItems else {
            return .failure(.invalidURL)
        }

        var token: String?
        var error: String?
        var state: String?

        for item in items {
            switch item.name {
            case "token":
                token = item.value
            case "error":
                error = item.value
            case "state":
                state = item.value
            default: break
            }
        }

        if let expectedState, let returnedState = state, returnedState != expectedState {
            return .failure(.invalidState)
        }

        if let token = token, !token.isEmpty {
            return .success(token)
        }
        if let error = error {
            return .failure(.oauth(error))
        }
        return .failure(.invalidCallback)
    }
}

public enum OAuthError: Error, LocalizedError {
    case invalidURL
    case invalidCallback
    case invalidState
    case oauth(String) // error message from provider

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "URL inválida para callback OAuth"
        case .invalidCallback: return "Callback OAuth inválido o sin token/error"
        case .invalidState: return "Estado OAuth inválido"
        case .oauth(let message): return "Error OAuth: \(message)"
        }
    }
}

// MARK: - OAuthService

/// Servicio de OAuth para Sign in with Apple, Google y GitHub.
/// Diseñado para compilar limpio tanto en ReelMind como en ReelMindShare.
/// Usa @available(iOS 17.0, *) para ASPresentationAnchor() y evita UIApplication.shared
/// en extensiones compilando condicionalmente.
@available(iOS 16.0, *)
public final class OAuthService: Sendable {

    // Evitar instanciación
    private init() {}

    // MARK: - Apple Sign in with ASAuthorizationAppleIDCredential (async/await)

    /// Inicia el flujo de Sign in with Apple usando ASAuthorizationAppleIDCredential.
    /// - Parameter credential: Las credenciales de Apple ID obtenidas de ASAuthorization.
    /// - Returns: `true` si la autenticación fue exitosa y se guardó el token.
    @available(iOS 16.0, *)
    @MainActor
    public static func signInWithApple(credential: ASAuthorizationAppleIDCredential) async throws -> Bool {
        guard let authorizationCode = credential.authorizationCode,
              let identityToken = credential.identityToken else {
            throw OAuthError.invalidCallback
        }

        let identityTokenString = String(data: identityToken, encoding: .utf8) ?? ""
        let fullName = credential.fullName?.description
        let email = credential.email

        return try await APIClient.shared.authenticateWithApple(
            identityToken: identityTokenString,
            authorizationCode: String(data: authorizationCode, encoding: .utf8),
            fullName: fullName,
            email: email
        )
    }

    // MARK: - Web OAuth (Google + GitHub) usando ASWebAuthenticationSession

    /// Inicia un flujo OAuth web genérico (Google, GitHub, etc.).
    /// - Parameter provider: Identificador del proveedor ("google" o "github").
    /// - Returns: `true` si el flujo completó y se guardó el token.
    @available(iOS 16.4, *)
    @MainActor
    public static func signInWithWebOAuth(
        provider: String,
        authenticate: ((URL, String) async throws -> URL)? = nil
    ) async throws -> Bool {
        // 1. Generar nonce de estado por intento (protección CSRF / login CSRF)
        let stateNonce = generateStateNonce()

        // 2. Construir la URL de inicio incluyendo el estado
        let startURL: URL
        do {
            startURL = try APIClient.shared.buildOAuthStartURL(provider: provider, state: stateNonce)
        } catch {
            throw OAuthError.invalidURL
        }

        // 3. Ejecutar flujo con WebAuthenticationSession de SwiftUI (provee presentationContext automáticamente)
        guard let authenticate else {
            throw OAuthError.invalidCallback
        }
        let callbackURL = try await authenticate(startURL, "reelmind")

        let result = callbackURL.oauthCallbackResult(expectedState: stateNonce)
        switch result {
        case .success(let token):
            return KeychainService.shared.save(key: "reelmind_api_token", value: token)
        case .failure(let oauthError):
            throw oauthError
        }
    }

    // MARK: - Pure URL Callback Parsing (testable without ASAuthorization)

    /// Generates an unpredictable per-attempt OAuth `state` nonce.
    nonisolated public static func generateStateNonce() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    /// Helper puro para extraer `token` o `error` de los query items de `reelmind://oauth-callback?...`.
    /// - Parameters:
    ///   - url: La URL de callback recibida después de que el usuario autoriza/deniega.
    ///   - expectedState: Nonce de estado generado al iniciar el flujo; si el callback incluye `state`, debe coincidir.
    /// - Returns: `token` String si se encuentra, o `OAuthError` si no.
    /// Esta función NO usa ASAuthorization ni UIApplication, por lo que es 100% testable en cualquier contexto.
    nonisolated public static func parseOAuthCallbackURL(_ url: URL, expectedState: String? = nil) -> Result<String, Error> {
        switch url.oauthCallbackResult(expectedState: expectedState) {
        case .success(let token):
            return .success(token)
        case .failure(let error):
            return .failure(error)
        }
    }
}