import Foundation

/// Lock-safe client-side backoff for failed login attempts.
///
/// After `failureThreshold` consecutive failures the tracker starts an exponential
/// cooldown (`baseDelay * 2^(failures - threshold)`, capped at `maxDelay`) and blocks
/// further attempts until the cooldown expires. A successful login resets the state.
public actor LoginBackoffTracker {
    public static let shared = LoginBackoffTracker()

    private let failureThreshold: Int
    private let baseDelay: TimeInterval
    private let maxDelay: TimeInterval
    private let now: @Sendable () -> Date
    private var consecutiveFailures = 0
    private var cooldownUntil: Date?

    public init(
        failureThreshold: Int = 3,
        baseDelay: TimeInterval = 2,
        maxDelay: TimeInterval = 30,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.failureThreshold = max(1, failureThreshold)
        self.baseDelay = max(0, baseDelay)
        self.maxDelay = max(baseDelay, maxDelay)
        self.now = now
    }

    /// Seconds remaining before another attempt is allowed (0 when not cooling down).
    public func remainingCooldown() -> TimeInterval {
        guard let cooldownUntil else { return 0 }
        return max(0, cooldownUntil.timeIntervalSince(now()))
    }

    /// Throws `ReelMindError.tooManyAttempts` while a cooldown is active.
    public func throwIfCoolingDown() throws {
        let remaining = remainingCooldown()
        guard remaining > 0 else { return }
        throw ReelMindError.tooManyAttempts(retryAfter: remaining)
    }

    /// Records a failed attempt and returns the newly enforced cooldown delay (0 if below threshold).
    @discardableResult
    public func recordFailure() -> TimeInterval {
        consecutiveFailures += 1
        guard consecutiveFailures >= failureThreshold else { return 0 }
        let exponent = Double(consecutiveFailures - failureThreshold)
        let delay = min(maxDelay, baseDelay * pow(2.0, exponent))
        cooldownUntil = now().addingTimeInterval(delay)
        return delay
    }

    /// Resets the failure counter and clears any active cooldown.
    public func recordSuccess() {
        consecutiveFailures = 0
        cooldownUntil = nil
    }

    public func reset() {
        recordSuccess()
    }
}

/// Domain adapter for authentication, OAuth and account lifecycle endpoints.
public struct AuthAdapter: Sendable {
    public static let shared = AuthAdapter()
    public static let allowedOAuthProviders: Set<String> = ["google", "github", "apple"]

    private let transport: HTTPTransport
    private let loginBackoff: LoginBackoffTracker

    public init(
        transport: HTTPTransport = .shared,
        loginBackoff: LoginBackoffTracker = .shared
    ) {
        self.transport = transport
        self.loginBackoff = loginBackoff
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
        try await loginBackoff.throwIfCoolingDown()
        let trimmedUsername = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = LoginBody(
            pin: pin.trimmingCharacters(in: .whitespacesAndNewlines),
            username: (trimmedUsername?.isEmpty ?? true) ? nil : trimmedUsername
        )
        do {
            let response: SessionResponse = try await transport.send(
                .post,
                path: "/api/auth/login",
                body: body,
                includesAuthorization: false
            )
            let succeeded = persistSession(response)
            if succeeded {
                await loginBackoff.recordSuccess()
            } else {
                await loginBackoff.recordFailure()
            }
            return succeeded
        } catch let error as ReelMindError {
            switch error {
            case .serverNotConfigured, .invalidURL:
                break
            default:
                await loginBackoff.recordFailure()
            }
            throw error
        }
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
        let cleanProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Self.allowedOAuthProviders.contains(cleanProvider) else {
            SecurityAuditLogger.shared.log(event: "Blocked OAuth start URL for disallowed provider: \(provider)", severity: .warning)
            throw ReelMindError.invalidURL
        }
        var queryItems = [URLQueryItem(name: "redirect_uri", value: "reelmind://oauth-callback")]
        if let state, !state.isEmpty {
            queryItems.append(URLQueryItem(name: "state", value: state))
        }
        return try transport.makeURL(
            path: "/api/auth/oauth/\(cleanProvider)/start",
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

    /// Attempts to notify the server (`POST /api/auth/logout`) and always clears
    /// the locally stored session token, even when offline.
    public func logoutRemote() async {
        _ = try? await transport.sendVoid(.post, path: "/api/auth/logout")
        transport.clearToken()
    }

    /// Verifies the configured server is reachable and healthy.
    public func healthCheck() async throws {
        try await transport.sendVoid(.get, path: "/api/health", includesAuthorization: false)
    }
}
