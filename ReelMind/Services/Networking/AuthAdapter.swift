import Foundation

/// Domain adapter for authentication, OAuth and account lifecycle endpoints.
public struct AuthAdapter: Sendable {
    public static let shared = AuthAdapter()

    private let transport: HTTPTransport

    public init(transport: HTTPTransport = .shared) {
        self.transport = transport
    }

    // MARK: - Payloads

    private struct RegisterBody: Encodable {
        let username: String
        let pin: String
        let accepted_terms: Bool
    }

    private struct LoginBody: Encodable {
        let pin: String
        let username: String?
    }

    private struct AppleAuthBody: Encodable {
        let identity_token: String
        let authorization_code: String
        let full_name: String
        let email: String
    }

    private struct SessionResponse: Decodable {
        let success: Bool
        let token: String?
        let message: String?
    }

    private func persistSession(_ response: SessionResponse) -> Bool {
        if let token = response.token, !token.isEmpty {
            transport.saveToken(token)
            return true
        }
        return response.success
    }

    // MARK: - Endpoints

    public func registerUser(username: String, pin: String, acceptedTerms: Bool = false) async throws -> Bool {
        let body = RegisterBody(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            pin: pin.trimmingCharacters(in: .whitespacesAndNewlines),
            accepted_terms: acceptedTerms
        )
        let response: SessionResponse = try await transport.send(
            .post,
            path: "/api/auth/register",
            body: body,
            includesAuthorization: false
        )
        return persistSession(response)
    }

    public func loginWithPIN(pin: String, username: String? = nil) async throws -> Bool {
        let trimmedUsername = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = LoginBody(
            pin: pin.trimmingCharacters(in: .whitespacesAndNewlines),
            username: (trimmedUsername?.isEmpty ?? true) ? nil : trimmedUsername
        )
        let response: SessionResponse = try await transport.send(
            .post,
            path: "/api/auth/login",
            body: body,
            includesAuthorization: false
        )
        return persistSession(response)
    }

    public func authenticateWithApple(identityToken: String, authorizationCode: String? = nil, fullName: String? = nil, email: String? = nil) async throws -> Bool {
        let body = AppleAuthBody(
            identity_token: identityToken,
            authorization_code: authorizationCode ?? "",
            full_name: fullName ?? "",
            email: email ?? ""
        )
        let response: SessionResponse = try await transport.send(
            .post,
            path: "/api/auth/oauth/apple",
            body: body,
            includesAuthorization: false
        )
        return persistSession(response)
    }

    public func buildOAuthStartURL(provider: String, state: String? = nil) throws -> URL {
        var queryItems = [URLQueryItem(name: "redirect_uri", value: "reelmind://oauth-callback")]
        if let state, !state.isEmpty {
            queryItems.append(URLQueryItem(name: "state", value: state))
        }
        return try transport.makeURL(
            path: "/api/auth/oauth/\(provider)/start",
            queryItems: queryItems
        )
    }

    public func checkAuthStatus() async throws -> AuthStatusResponse {
        try await transport.send(.get, path: "/api/auth/status")
    }

    public func deleteAccount() async throws {
        try await transport.sendVoid(.delete, path: "/api/auth/account")
        transport.clearToken()
    }

    /// Clears the locally stored session token.
    public func logout() {
        transport.clearToken()
    }

    /// Verifies the configured server is reachable and healthy.
    public func healthCheck() async throws {
        try await transport.sendVoid(.get, path: "/api/health", includesAuthorization: false)
    }
}
