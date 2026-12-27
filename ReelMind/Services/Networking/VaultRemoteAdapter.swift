import Foundation

/// Domain adapter for remote vault operations: reels, folders, organizations,
/// saved prompts, and AI features (optimize / ask / translate).
public struct VaultRemoteAdapter: Sendable {
    public static let shared = VaultRemoteAdapter()

    private let transport: HTTPTransport

    public init(transport: HTTPTransport = .shared) {
        self.transport = transport
    }

    // MARK: - Reels

    public func fetchReels(folderId: String? = nil, status: String? = nil, orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [Reel] {
        var queryItems: [URLQueryItem] = []
        if let folderId = folderId, !folderId.isEmpty {
            let safeFolderId = try HTTPTransport.sanitizePathSegment(folderId)
            queryItems.append(URLQueryItem(name: "folder_id", value: safeFolderId))
        }
        if let status = status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let orgId = orgId, !orgId.isEmpty {
            let safeOrgId = try HTTPTransport.sanitizePathSegment(orgId)
            queryItems.append(URLQueryItem(name: "org_id", value: safeOrgId))
        }
        if let limit = limit {
            queryItems.append(URLQueryItem(name: "limit", value: "\(limit)"))
        }
        if let offset = offset {
            queryItems.append(URLQueryItem(name: "offset", value: "\(offset)"))
        }
        return try await transport.send(.get, path: "/api/reels", queryItems: queryItems)
    }

    public func analyzeReel(url rawUrl: String, folderId: String? = nil, orgId: String? = nil) async throws -> Reel {
        let safeFolderId: String? = folderId != nil ? try HTTPTransport.sanitizePathSegment(folderId!) : nil
        let safeOrgId: String? = orgId != nil ? try HTTPTransport.sanitizePathSegment(orgId!) : nil
        let body = ReelAnalyzeRequest(url: rawUrl, folderId: safeFolderId, orgId: safeOrgId)
        return try await transport.send(.post, path: "/api/reels/analyze", body: body)
    }

    public func updateReel(id: String, update: ReelUpdateRequest) async throws -> Reel {
        let safeId = try transport.encodedPathSegment(id)
        return try await transport.send(.patch, path: "/api/reels/\(safeId)", body: update)
    }

    public func deleteReel(id: String) async throws {
        let safeId = try transport.encodedPathSegment(id)
        try await transport.sendVoid(.delete, path: "/api/reels/\(safeId)")
    }

    public func copyReel(id: String, toOrganization targetOrgId: String?) async throws -> Reel {
        let safeId = try transport.encodedPathSegment(id)
        struct Body: Encodable { let target_org_id: String? }
        return try await transport.send(
            .post,
            path: "/api/reels/\(safeId)/copy",
            body: Body(target_org_id: targetOrgId)
        )
    }

    // MARK: - Folders

    public func fetchFolders(mediaType: String? = nil, orgId: String? = nil) async throws -> [Folder] {
        var queryItems: [URLQueryItem] = []
        if let mediaType = mediaType, !mediaType.isEmpty {
            queryItems.append(URLQueryItem(name: "media_type", value: mediaType))
        }
        if let orgId = orgId, !orgId.isEmpty {
            let safeOrgId = try HTTPTransport.sanitizePathSegment(orgId)
            queryItems.append(URLQueryItem(name: "org_id", value: safeOrgId))
        }
        return try await transport.send(.get, path: "/api/folders", queryItems: queryItems)
    }

    public func createFolder(request folderReq: FolderCreateRequest) async throws -> Folder {
        try await transport.send(.post, path: "/api/folders", body: folderReq)
    }

    public func updateFolder(id: String, name: String) async throws {
        let safeId = try transport.encodedPathSegment(id)
        struct Body: Encodable { let name: String }
        try await transport.sendVoid(
            .patch,
            path: "/api/folders/\(safeId)",
            body: Body(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        )
    }

    public func deleteFolder(id: String) async throws {
        let safeId = try transport.encodedPathSegment(id)
        try await transport.sendVoid(.delete, path: "/api/folders/\(safeId)")
    }

    // MARK: - Organizations (GitHub-style shared workspaces)

    public func fetchOrganizations() async throws -> [Organization] {
        try await transport.send(.get, path: "/api/orgs")
    }

    public func createOrganization(name: String, description: String = "") async throws -> Organization {
        struct Body: Encodable {
            let name: String
            let description: String
        }
        let body = Body(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return try await transport.send(.post, path: "/api/orgs", body: body)
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        struct Body: Encodable {
            let name: String?
            let logo_data: String?
        }
        var trimmedName: String?
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw ReelMindError.serverError(message: "El nombre de la organización no puede estar vacío.")
            }
            trimmedName = trimmed
        }
        guard trimmedName != nil || logoData != nil else {
            throw ReelMindError.serverError(message: "No hay cambios que guardar en la organización.")
        }
        let safeId = try transport.encodedPathSegment(id)
        return try await transport.send(
            .put,
            path: "/api/orgs/\(safeId)",
            body: Body(name: trimmedName, logo_data: logoData)
        )
    }

    public func fetchOrganizationDetail(orgId: String) async throws -> OrganizationDetail {
        let safeOrgId = try transport.encodedPathSegment(orgId)
        return try await transport.send(.get, path: "/api/orgs/\(safeOrgId)")
    }

    public func addOrganizationMember(orgId: String, username: String, role: String = "member") async throws -> OrganizationMember {
        let safeOrgId = try transport.encodedPathSegment(orgId)
        struct Body: Encodable {
            let username: String
            let role: String
        }
        let body = Body(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            role: role
        )
        return try await transport.send(.post, path: "/api/orgs/\(safeOrgId)/members", body: body)
    }

    public func removeOrganizationMember(orgId: String, userId: String) async throws -> Bool {
        let safeOrgId = try transport.encodedPathSegment(orgId)
        let safeUserId = try transport.encodedPathSegment(userId)
        try await transport.sendVoid(.delete, path: "/api/orgs/\(safeOrgId)/members/\(safeUserId)")
        return true
    }

    // MARK: - Prompt Studio & Ask Vault

    public func optimizePrompt(request optReq: PromptOptimizeRequest) async throws -> PromptOptimizeResponse {
        try await transport.send(.post, path: "/api/prompts/optimize", body: optReq)
    }

    public func askVault(question: String, orgId: String? = nil) async throws -> VaultAskResponse {
        var queryItems: [URLQueryItem] = []
        if let orgId = orgId, !orgId.isEmpty {
            let safeOrgId = try HTTPTransport.sanitizePathSegment(orgId)
            queryItems.append(URLQueryItem(name: "org_id", value: safeOrgId))
        }
        return try await transport.send(
            .post,
            path: "/api/vault/ask",
            queryItems: queryItems,
            body: VaultAskRequest(question: question)
        )
    }

    // MARK: - Saved Prompts (Personal & Organization Sync)

    public func fetchSavedPrompts(orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [SavedPrompt] {
        var queryItems: [URLQueryItem] = []
        if let orgId = orgId, !orgId.isEmpty {
            let safeOrgId = try HTTPTransport.sanitizePathSegment(orgId)
            queryItems.append(URLQueryItem(name: "org_id", value: safeOrgId))
        }
        if let limit = limit {
            queryItems.append(URLQueryItem(name: "limit", value: "\(limit)"))
        }
        if let offset = offset {
            queryItems.append(URLQueryItem(name: "offset", value: "\(offset)"))
        }
        return try await transport.send(.get, path: "/api/saved-prompts", queryItems: queryItems)
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        struct CreateBody: Encodable {
            let title: String
            let content: String
            let english_content: String
            let target_model: String
            let category: String
            let tags: [String]
            let is_favorite: Bool
            let org_id: String?
        }
        let orgIdValue: String?
        if prompt.orgId == nil {
            orgIdValue = nil
        } else {
            orgIdValue = try HTTPTransport.sanitizePathSegment(prompt.orgId!)
        }
        let body = CreateBody(
            title: prompt.title,
            content: prompt.content,
            english_content: prompt.englishContent,
            target_model: prompt.targetModel,
            category: prompt.category,
            tags: prompt.tags,
            is_favorite: prompt.isFavorite,
            org_id: orgIdValue
        )
        return try await transport.send(.post, path: "/api/saved-prompts", body: body)
    }

    public func updateSavedPrompt(id: String, prompt: SavedPrompt) async throws -> SavedPrompt {
        let safeId = try transport.encodedPathSegment(id)
        struct UpdateBody: Encodable {
            let title: String
            let content: String
            let english_content: String
            let target_model: String
            let category: String
            let tags: [String]
            let is_favorite: Bool
        }
        let body = UpdateBody(
            title: prompt.title,
            content: prompt.content,
            english_content: prompt.englishContent,
            target_model: prompt.targetModel,
            category: prompt.category,
            tags: prompt.tags,
            is_favorite: prompt.isFavorite
        )
        return try await transport.send(.patch, path: "/api/saved-prompts/\(safeId)", body: body)
    }

    public func deleteSavedPrompt(id: String) async throws {
        let safeId = try transport.encodedPathSegment(id)
        try await transport.sendVoid(.delete, path: "/api/saved-prompts/\(safeId)")
    }

    public func analyzeAndTranslateSavedPrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        struct Body: Encodable {
            let text: String
            let categories: [String]
        }
        return try await transport.send(
            .post,
            path: "/api/saved-prompts/translate",
            body: Body(text: text, categories: categories)
        )
    }
}
