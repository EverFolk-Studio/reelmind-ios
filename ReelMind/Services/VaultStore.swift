import Foundation

/// Single seam behind which `VaultRepository` hides its local vs. remote storage strategy.
/// Both adapters are stateless value types, so they are trivially `Sendable`.
public protocol VaultStore: Sendable {
    var isLocal: Bool { get }
    var hasAICredentials: Bool { get }

    func fetchReels(orgId: String?, folderId: String?) async throws -> [Reel]
    func fetchReel(id: String) async throws -> Reel
    func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel
    func updateReel(id: String, request: ReelUpdateRequest) async throws -> Reel
    func deleteReel(id: String) async throws

    func fetchFolders(orgId: String?) async throws -> [Folder]
    func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder
    func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder
    func deleteFolder(id: String) async throws

    func fetchOrganizations() async throws -> [Organization]
    func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization

    func fetchSavedPrompts(orgId: String?) async throws -> [SavedPrompt]
    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt
    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt
    func deleteSavedPrompt(id: String) async throws

    func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata

    func purgeAllData(deleteRemoteAccount: Bool) async throws
}

public extension VaultStore {
    /// Backwards-compatible rename-only entry point.
    func updateOrganization(id: String, name: String) async throws -> Organization {
        try await updateOrganization(id: id, name: name, logoData: nil)
    }
}

// MARK: - Local Adapter (on-device App Group JSON vault + Gemini)

public struct LocalVaultAdapter: VaultStore {
    public init() {}

    public var isLocal: Bool { true }
    public var hasAICredentials: Bool { GeminiService.shared.hasApiKey }

    private var service: LocalVaultService { LocalVaultService.shared }

    public func fetchReels(orgId: String?, folderId: String?) async throws -> [Reel] {
        let all = await service.loadReels()
        return all.filter { reel in
            if reel.orgId != orgId { return false }
            if let folderId, !folderId.isEmpty {
                return reel.folderId == folderId
            }
            return true
        }
    }

    // MARK: - CloudKit Sync Trigger
    //
    // Note: CloudKit sync triggering is handled from the UI layer (SettingsViewModel)
    // via the syncICloudNow() method, to avoid cross-target import issues between
    // ReelMind and ReelMindShare. Local modifications are saved locally first,
    // and users can initiate iCloud sync manually.

    public func fetchReel(id: String) async throws -> Reel {
        let all = await service.loadReels()
        guard let reel = all.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Reel not found in local vault.")
        }
        return reel
    }

    public func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel {
        var reel = try await GeminiService.shared.analyzeContent(urlOrText: url)
        reel.orgId = orgId
        reel.aiTools = []
        await service.addOrUpdateReel(reel)
        return reel
    }

    public func updateReel(id: String, request update: ReelUpdateRequest) async throws -> Reel {
        var existing = await service.loadReels()
        guard let index = existing.firstIndex(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Reel not found in local vault.")
        }
        var reel = existing[index]
        if let status = update.status { reel.status = status }
        if let notes = update.userNotes { reel.userNotes = notes }
        if let title = update.title { reel.title = title }
        if let tags = update.tags { reel.tags = tags }
        if let aiTools = update.aiTools { reel.aiTools = aiTools }
        if let folderId = update.folderId {
            if folderId.isEmpty {
                reel.folderId = nil
                reel.folderName = nil
            } else {
                reel.folderId = folderId
                let folders = await service.loadFolders()
                reel.folderName = folders.first(where: { $0.id == folderId })?.name
            }
        }
        existing[index] = reel
        await service.saveReels(existing)
        return reel
    }

    public func deleteReel(id: String) async throws {
        await service.deleteReel(id: id)
    }

    public func fetchFolders(orgId: String?) async throws -> [Folder] {
        let folders = await service.loadFolders()
        let reels = await service.loadReels().filter { $0.orgId == orgId }
        return folders.map { folder in
            let count = reels.filter { $0.folderId == folder.id }.count
            var updated = folder
            updated.reelCount = count
            updated.totalReelCount = count
            return updated
        }
    }

    public func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = Folder(name: cleanName, icon: icon, orgId: orgId)
        await service.addFolder(folder)
        return folder
    }

    public func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder {
        var folders = await service.loadFolders()
        guard let index = folders.firstIndex(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Folder not found in local vault.")
        }
        var folder = folders[index]
        let previousName = folder.name
        if let name, !name.isEmpty { folder.name = name }
        if let icon, !icon.isEmpty { folder.icon = icon }
        folders[index] = folder
        await service.saveFolders(folders)

        if folder.name != previousName {
            var reels = await service.loadReels()
            var changed = false
            for i in reels.indices where reels[i].folderId == id {
                reels[i].folderName = folder.name
                changed = true
            }
            if changed { await service.saveReels(reels) }
        }
        return folder
    }

    public func deleteFolder(id: String) async throws {
        await service.deleteFolder(id: id)
    }

    public func fetchOrganizations() async throws -> [Organization] {
        await LocalVaultService.shared.loadOrganizations()
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        var orgs = await LocalVaultService.shared.loadOrganizations()
        if let index = orgs.firstIndex(where: { $0.id == id }) {
            var org = orgs[index]
            let newName = name ?? org.name
            let newLogoData = logoData ?? org.logoData
            let newUpdatedAt = ISO8601DateFormatter().string(from: Date())
            let updatedOrg = Organization(
                id: org.id,
                name: newName,
                slug: org.slug,
                description: org.description,
                ownerId: org.ownerId,
                ownerUsername: org.ownerUsername,
                role: org.role,
                membersCount: org.membersCount,
                reelsCount: org.reelsCount,
                createdAt: org.createdAt,
                updatedAt: newUpdatedAt,
                logoData: newLogoData
            )
            await LocalVaultService.shared.addOrUpdateOrganization(updatedOrg)
            return updatedOrg
        }
        throw ReelMindError.serverError(message: "Organization with id \(id) not found in local vault.")
    }

    public func fetchSavedPrompts(orgId: String?) async throws -> [SavedPrompt] {
        let all = await service.loadPrompts()
        return all.filter { $0.orgId == orgId }
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        await service.addOrUpdatePrompt(prompt)
        return prompt
    }

    public func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        await service.addOrUpdatePrompt(prompt)
        return prompt
    }

    public func deleteSavedPrompt(id: String) async throws {
        await service.deletePrompt(id: id)
    }

    public func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        try await GeminiService.shared.analyzeAndTranslatePrompt(text, availableCategories: categories)
    }

    public func purgeAllData(deleteRemoteAccount: Bool) async throws {
        await service.saveReels([])
        await service.savePrompts([])
        await service.saveFolders([])
    }
}

// MARK: - Remote Adapter (self-hosted ReelMind API)

public struct RemoteAPIAdapter: VaultStore {
    public init() {}

    public var isLocal: Bool { false }
    public var hasAICredentials: Bool { true }

    private var client: APIClient { APIClient.shared }

    public func fetchReels(orgId: String?, folderId: String?) async throws -> [Reel] {
        try await client.fetchReels(folderId: folderId, orgId: orgId)
    }

    public func fetchReel(id: String) async throws -> Reel {
        let reels = try await client.fetchReels()
        guard let reel = reels.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Reel not found on server.")
        }
        return reel
    }

    public func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel {
        try await client.analyzeReel(url: url, orgId: orgId)
    }

    public func updateReel(id: String, request: ReelUpdateRequest) async throws -> Reel {
        try await client.updateReel(id: id, update: request)
    }

    public func deleteReel(id: String) async throws {
        try await client.deleteReel(id: id)
    }

    public func fetchFolders(orgId: String?) async throws -> [Folder] {
        try await client.fetchFolders(orgId: orgId)
    }

    public func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client.createFolder(
            request: FolderCreateRequest(name: cleanName, icon: icon, orgId: orgId)
        )
    }

    public func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder {
        if let name, !name.isEmpty {
            try await client.updateFolder(id: id, name: name)
        }
        let folders = try await client.fetchFolders()
        guard let folder = folders.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Folder not found on server.")
        }
        return folder
    }

    public func deleteFolder(id: String) async throws {
        try await client.deleteFolder(id: id)
    }

    public func fetchOrganizations() async throws -> [Organization] {
        try await client.fetchOrganizations()
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        try await client.updateOrganization(id: id, name: name, logoData: logoData)
    }

    public func fetchSavedPrompts(orgId: String?) async throws -> [SavedPrompt] {
        try await client.fetchSavedPrompts(orgId: orgId)
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await client.createSavedPrompt(prompt)
    }

    public func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await client.updateSavedPrompt(id: prompt.id, prompt: prompt)
    }

    public func deleteSavedPrompt(id: String) async throws {
        try await client.deleteSavedPrompt(id: id)
    }

    public func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        try await client.analyzeAndTranslateSavedPrompt(text, categories: categories)
    }

    public func purgeAllData(deleteRemoteAccount: Bool) async throws {
        if deleteRemoteAccount {
            try await client.deleteAccount()
        }
    }
}
