import Foundation

/// Thin facade over domain adapters backed by `HTTPTransport`.
///
/// Public signatures are preserved for existing callers (views, view models,
/// repositories, services) and app extensions. New code may depend directly on
/// `AuthAdapter`, `SubscriptionAdapter`, or `VaultRemoteAdapter`.
public final class APIClient: Sendable {
    public static let shared = APIClient()

    private let auth: AuthAdapter
    private let subscriptions: SubscriptionAdapter
    private let vault: VaultRemoteAdapter

    private init(
        auth: AuthAdapter = .shared,
        subscriptions: SubscriptionAdapter = .shared,
        vault: VaultRemoteAdapter = .shared
    ) {
        self.auth = auth
        self.subscriptions = subscriptions
        self.vault = vault
    }

    // MARK: - Reels Endpoints

    public func fetchReels(folderId: String? = nil, status: String? = nil, orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [Reel] {
        try await vault.fetchReels(folderId: folderId, status: status, orgId: orgId, limit: limit, offset: offset)
    }

    public func analyzeReel(url rawUrl: String, folderId: String? = nil, orgId: String? = nil) async throws -> Reel {
        try await vault.analyzeReel(url: rawUrl, folderId: folderId, orgId: orgId)
    }

    public func updateReel(id: String, update: ReelUpdateRequest) async throws -> Reel {
        try await vault.updateReel(id: id, update: update)
    }

    public func deleteReel(id: String) async throws {
        try await vault.deleteReel(id: id)
    }

    public func copyReel(id: String, toOrganization targetOrgId: String?) async throws -> Reel {
        try await vault.copyReel(id: id, toOrganization: targetOrgId)
    }

    // MARK: - Folders Endpoints

    public func fetchFolders(mediaType: String? = nil, orgId: String? = nil) async throws -> [Folder] {
        try await vault.fetchFolders(mediaType: mediaType, orgId: orgId)
    }

    public func createFolder(request folderReq: FolderCreateRequest) async throws -> Folder {
        try await vault.createFolder(request: folderReq)
    }

    public func updateFolder(id: String, name: String) async throws {
        try await vault.updateFolder(id: id, name: name)
    }

    public func deleteFolder(id: String) async throws {
        try await vault.deleteFolder(id: id)
    }

    // MARK: - Organizations Endpoints

    public func fetchOrganizations() async throws -> [Organization] {
        try await vault.fetchOrganizations()
    }

    public func createOrganization(name: String, description: String = "") async throws -> Organization {
        try await vault.createOrganization(name: name, description: description)
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        try await vault.updateOrganization(id: id, name: name, logoData: logoData)
    }

    public func fetchOrganizationDetail(orgId: String) async throws -> OrganizationDetail {
        try await vault.fetchOrganizationDetail(orgId: orgId)
    }

    public func addOrganizationMember(orgId: String, username: String, role: String = "member") async throws -> OrganizationMember {
        try await vault.addOrganizationMember(orgId: orgId, username: username, role: role)
    }

    public func removeOrganizationMember(orgId: String, userId: String) async throws -> Bool {
        try await vault.removeOrganizationMember(orgId: orgId, userId: userId)
    }

    // MARK: - Prompt Studio & Ask Vault

    public func optimizePrompt(request optReq: PromptOptimizeRequest) async throws -> PromptOptimizeResponse {
        try await vault.optimizePrompt(request: optReq)
    }

    public func askVault(question: String, orgId: String? = nil) async throws -> VaultAskResponse {
        try await vault.askVault(question: question, orgId: orgId)
    }

    // MARK: - Saved Prompts Endpoints

    public func fetchSavedPrompts(orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [SavedPrompt] {
        try await vault.fetchSavedPrompts(orgId: orgId, limit: limit, offset: offset)
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await vault.createSavedPrompt(prompt)
    }

    public func updateSavedPrompt(id: String, prompt: SavedPrompt) async throws -> SavedPrompt {
        try await vault.updateSavedPrompt(id: id, prompt: prompt)
    }

    public func deleteSavedPrompt(id: String) async throws {
        try await vault.deleteSavedPrompt(id: id)
    }

    public func analyzeAndTranslateSavedPrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        try await vault.analyzeAndTranslateSavedPrompt(text, categories: categories)
    }

    // MARK: - Authentication & Status

    public func registerUser(username: String, pin: String, acceptedTerms: Bool = false) async throws -> Bool {
        try await auth.registerUser(username: username, pin: pin, acceptedTerms: acceptedTerms)
    }

    public func loginWithPIN(pin: String, username: String? = nil) async throws -> Bool {
        try await auth.loginWithPIN(pin: pin, username: username)
    }

    public func checkAuthStatus() async throws -> AuthStatusResponse {
        try await auth.checkAuthStatus()
    }

    /// Verifies the configured server is reachable (`GET /api/health`) without authentication.
    public func checkHealth() async throws {
        try await auth.healthCheck()
    }

    public func deleteAccount() async throws {
        try await auth.deleteAccount()
    }

    /// Notifies the server of logout (best effort) and clears the local session token.
    public func logout() async {
        await auth.logoutRemote()
    }

    // MARK: - OAuth Endpoints

    public func authenticateWithApple(identityToken: String, authorizationCode: String? = nil, fullName: String? = nil, email: String? = nil) async throws -> Bool {
        try await auth.authenticateWithApple(
            identityToken: identityToken,
            authorizationCode: authorizationCode,
            fullName: fullName,
            email: email
        )
    }

    public func buildOAuthStartURL(provider: String, state: String? = nil) throws -> URL {
        try auth.buildOAuthStartURL(provider: provider, state: state)
    }

    // MARK: - Subscription

    public func verifyCloudSubscription(signedTransactionJWS: String) async throws -> Bool {
        try await subscriptions.verifyCloudSubscription(signedTransactionJWS: signedTransactionJWS)
    }
}
