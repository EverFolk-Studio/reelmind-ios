import Foundation

// MARK: - Vault Store Seam (internal storage strategy)
//
// `VaultStore` is the internal strategy seam behind `VaultRepository`. It is
// deliberately not part of the public Vault interface: callers only talk to
// `VaultRepository`, while tests and the repository can swap the storage
// strategy through dependency injection.

/// Single seam behind which `VaultRepository` hides its local vs. remote storage strategy.
/// Both adapters are stateless value types, so they are trivially `Sendable`.
protocol VaultStore: Sendable {
    var isLocal: Bool { get }
    var hasAICredentials: Bool { get }

    func fetchReels(orgId: String?, folderId: String?, limit: Int?, offset: Int?) async throws -> [Reel]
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

    func fetchSavedPrompts(orgId: String?, limit: Int?, offset: Int?) async throws -> [SavedPrompt]
    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt
    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt
    func deleteSavedPrompt(id: String) async throws

    func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata

    func purgeAllData(deleteRemoteAccount: Bool) async throws
}

extension VaultStore {
    /// Backwards-compatible rename-only entry point.
    func updateOrganization(id: String, name: String) async throws -> Organization {
        try await updateOrganization(id: id, name: name, logoData: nil)
    }

    /// Backwards-compatible convenience overload preserving the pre-pagination signature.
    func fetchReels(orgId: String?, folderId: String?) async throws -> [Reel] {
        try await fetchReels(orgId: orgId, folderId: folderId, limit: nil, offset: nil)
    }

    /// Backwards-compatible convenience overload preserving the pre-pagination signature.
    func fetchSavedPrompts(orgId: String?) async throws -> [SavedPrompt] {
        try await fetchSavedPrompts(orgId: orgId, limit: nil, offset: nil)
    }
}

// MARK: - Local Adapter (on-device App Group JSON vault + Gemini)

struct LocalVaultAdapter: VaultStore {
    init() {}

    var isLocal: Bool { true }
    var hasAICredentials: Bool { GeminiService.shared.hasApiKey }

    private var service: LocalVaultService { LocalVaultService.shared }

    func fetchReels(orgId: String?, folderId: String?, limit: Int?, offset: Int?) async throws -> [Reel] {
        let all = await service.loadReels()
        let filtered = all.filter { reel in
            if reel.orgId != orgId { return false }
            if let folderId, !folderId.isEmpty {
                return reel.folderId == folderId
            }
            return true
        }
        guard limit != nil || offset != nil else { return filtered }
        let sorted = filtered.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id < rhs.id
        }
        return Self.paginated(sorted, limit: limit, offset: offset)
    }

    /// Slices an already ordered collection using defensive 0-based bounds.
    /// Non-positive limits return an empty page; missing offsets start at 0.
    private static func paginated<T>(_ items: [T], limit: Int?, offset: Int?) -> [T] {
        let start = min(max(offset ?? 0, 0), items.count)
        guard let limit else {
            return Array(items[start...])
        }
        guard limit > 0, start < items.count else { return [] }
        let end = min(start + limit, items.count)
        return Array(items[start..<end])
    }

    // MARK: - CloudKit Sync Trigger
    //
    // Note: CloudKit sync triggering is handled from the UI layer (SettingsViewModel)
    // via the syncICloudNow() method, to avoid cross-target import issues between
    // ReelMind and ReelMindShare. Local modifications are saved locally first,
    // and users can initiate iCloud sync manually.

    func fetchReel(id: String) async throws -> Reel {
        let all = await service.loadReels()
        guard let reel = all.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Reel not found in local vault.")
        }
        return reel
    }

    func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel {
        var reel = try await GeminiService.shared.analyzeContent(urlOrText: url)
        reel.orgId = orgId
        reel.aiTools = []
        await service.addOrUpdateReel(reel)
        return reel
    }

    func updateReel(id: String, request update: ReelUpdateRequest) async throws -> Reel {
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

    func deleteReel(id: String) async throws {
        await service.deleteReel(id: id)
    }

    func fetchFolders(orgId: String?) async throws -> [Folder] {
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

    func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = Folder(name: cleanName, icon: icon, orgId: orgId)
        await service.addFolder(folder)
        return folder
    }

    func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder {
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

    func deleteFolder(id: String) async throws {
        await service.deleteFolder(id: id)
    }

    func fetchOrganizations() async throws -> [Organization] {
        await LocalVaultService.shared.loadOrganizations()
    }

    func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        let orgs = await LocalVaultService.shared.loadOrganizations()
        if let index = orgs.firstIndex(where: { $0.id == id }) {
            let org = orgs[index]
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

    func fetchSavedPrompts(orgId: String?, limit: Int?, offset: Int?) async throws -> [SavedPrompt] {
        let all = await service.loadPrompts()
        let filtered = all.filter { $0.orgId == orgId }
        guard limit != nil || offset != nil else { return filtered }
        let sorted = filtered.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id < rhs.id
        }
        return Self.paginated(sorted, limit: limit, offset: offset)
    }

    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        await service.addOrUpdatePrompt(prompt)
        return prompt
    }

    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        await service.addOrUpdatePrompt(prompt)
        return prompt
    }

    func deleteSavedPrompt(id: String) async throws {
        await service.deletePrompt(id: id)
    }

    func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        try await GeminiService.shared.analyzeAndTranslatePrompt(text, availableCategories: categories)
    }

    func purgeAllData(deleteRemoteAccount: Bool) async throws {
        await service.purgeAllData()
    }
}

// MARK: - Remote Adapter (self-hosted ReelMind API)

struct RemoteAPIAdapter: VaultStore {
    init() {}

    var isLocal: Bool { false }
    var hasAICredentials: Bool { true }

    private var client: APIClient { APIClient.shared }

    func fetchReels(orgId: String?, folderId: String?, limit: Int?, offset: Int?) async throws -> [Reel] {
        try await client.fetchReels(folderId: folderId, orgId: orgId, limit: limit, offset: offset)
    }

    func fetchReel(id: String) async throws -> Reel {
        let reels = try await client.fetchReels()
        guard let reel = reels.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Reel not found on server.")
        }
        return reel
    }

    func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel {
        try await client.analyzeReel(url: url, orgId: orgId)
    }

    func updateReel(id: String, request: ReelUpdateRequest) async throws -> Reel {
        try await client.updateReel(id: id, update: request)
    }

    func deleteReel(id: String) async throws {
        try await client.deleteReel(id: id)
    }

    func fetchFolders(orgId: String?) async throws -> [Folder] {
        try await client.fetchFolders(orgId: orgId)
    }

    func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client.createFolder(
            request: FolderCreateRequest(name: cleanName, icon: icon, orgId: orgId)
        )
    }

    func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder {
        if let name, !name.isEmpty {
            try await client.updateFolder(id: id, name: name)
        }
        let folders = try await client.fetchFolders()
        guard let folder = folders.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Folder not found on server.")
        }
        return folder
    }

    func deleteFolder(id: String) async throws {
        try await client.deleteFolder(id: id)
    }

    func fetchOrganizations() async throws -> [Organization] {
        try await client.fetchOrganizations()
    }

    func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        try await client.updateOrganization(id: id, name: name, logoData: logoData)
    }

    func fetchSavedPrompts(orgId: String?, limit: Int?, offset: Int?) async throws -> [SavedPrompt] {
        try await client.fetchSavedPrompts(orgId: orgId, limit: limit, offset: offset)
    }

    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await client.createSavedPrompt(prompt)
    }

    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await client.updateSavedPrompt(id: prompt.id, prompt: prompt)
    }

    func deleteSavedPrompt(id: String) async throws {
        try await client.deleteSavedPrompt(id: id)
    }

    func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        try await client.analyzeAndTranslateSavedPrompt(text, categories: categories)
    }

    func purgeAllData(deleteRemoteAccount: Bool) async throws {
        if deleteRemoteAccount {
            try await client.deleteAccount()
        }
    }
}

// MARK: - Vault Repository (single public Vault interface)

public final class VaultRepository: Sendable {
    public static let shared = VaultRepository()

    private let localAdapter: any VaultStore
    private let remoteAdapter: any VaultStore
    private let modeProvider: @Sendable () -> Bool

    /// The single seam used by every vault operation. Resolves on every call so a
    /// runtime switch between standalone and server mode is picked up immediately.
    var activeStore: any VaultStore {
        modeProvider() ? remoteAdapter : localAdapter
    }

    init(
        localAdapter: any VaultStore = LocalVaultAdapter(),
        remoteAdapter: any VaultStore = RemoteAPIAdapter(),
        modeProvider: @escaping @Sendable () -> Bool = {
            UserDefaults.migrateSharedKeysIfNeeded()
            return UserDefaults.appGroup.bool(forKey: "reelmind_use_server_mode")
        }
    ) {
        self.localAdapter = localAdapter
        self.remoteAdapter = remoteAdapter
        self.modeProvider = modeProvider
    }

    public var isServerModeEnabled: Bool {
        modeProvider()
    }

    public var hasAICredentials: Bool {
        activeStore.hasAICredentials
    }

    // MARK: - Reels

    public func fetchReels(
        folderId: String? = nil,
        orgId: String? = nil,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> [Reel] {
        try await activeStore.fetchReels(orgId: orgId, folderId: folderId, limit: limit, offset: offset)
    }

    public func fetchReel(id: String) async throws -> Reel {
        try await activeStore.fetchReel(id: id)
    }

    public func analyzeReel(url: String, folderId: String? = nil, orgId: String? = nil) async throws -> Reel {
        let reel = try await activeStore.analyzeAndSaveReel(url: url, orgId: orgId)
        guard let folderId, !folderId.isEmpty else { return reel }
        return try await activeStore.updateReel(id: reel.id, request: ReelUpdateRequest(folderId: folderId))
    }

    public func updateReel(id: String, update: ReelUpdateRequest) async throws -> Reel {
        try await activeStore.updateReel(id: id, request: update)
    }

    public func deleteReel(id: String) async throws {
        try await activeStore.deleteReel(id: id)
    }

    // MARK: - Folders

    public func fetchFolders(orgId: String? = nil) async throws -> [Folder] {
        try await activeStore.fetchFolders(orgId: orgId)
    }

    public func createFolder(name: String, icon: String = "📁", orgId: String? = nil) async throws -> Folder {
        try await activeStore.createFolder(name: name, icon: icon, orgId: orgId)
    }

    public func renameFolder(id: String, name: String) async throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await activeStore.updateFolder(id: id, name: cleanName, icon: nil)
    }

    public func deleteFolder(id: String) async throws {
        try await activeStore.deleteFolder(id: id)
    }

    // MARK: - Organizations

    public func fetchOrganizations() async throws -> [Organization] {
        try await activeStore.fetchOrganizations()
    }

    public func createOrganization(name: String, description: String = "") async throws -> Organization {
        if isServerModeEnabled {
            return try await APIClient.shared.createOrganization(name: name, description: description)
        }
        let org = Organization(
            id: UUID().uuidString,
            name: name,
            slug: name.lowercased().replacingOccurrences(of: " ", with: "-"),
            description: description,
            ownerId: "local",
            ownerUsername: "iCloud",
            role: "owner",
            membersCount: 1,
            reelsCount: 0,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            updatedAt: ISO8601DateFormatter().string(from: Date())
        )
        await LocalVaultService.shared.addOrUpdateOrganization(org)
        return org
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        try await activeStore.updateOrganization(id: id, name: name, logoData: logoData)
    }

    public func updateOrganization(id: String, name: String) async throws -> Organization {
        try await updateOrganization(id: id, name: name, logoData: nil)
    }

    // MARK: - Cross-space Operations

    public func copyReel(_ reel: Reel, toOrganization targetOrgId: String?) async throws -> Reel {
        if isServerModeEnabled {
            return try await APIClient.shared.copyReel(id: reel.id, toOrganization: targetOrgId)
        } else {
            let existing = await LocalVaultService.shared.loadReels().filter { $0.orgId == targetOrgId }
            let targetNorm = URLValidator.normalizedURL(reel.url)
            if let dup = existing.first(where: { URLValidator.normalizedURL($0.url) == targetNorm }) {
                throw ReelMindError.serverError(message: "Este reel ya existe en el espacio destino: «\(dup.title)».")
            }
            let now = ISO8601DateFormatter().string(from: Date())
            var copy = reel
            copy = Reel(
                id: UUID().uuidString,
                url: reel.url,
                platform: reel.platform,
                author: reel.author,
                authorUrl: reel.authorUrl,
                originalTitle: reel.originalTitle,
                thumbnailUrl: reel.thumbnailUrl,
                duration: reel.duration,
                title: reel.title,
                summary: reel.summary,
                aiTools: reel.aiTools,
                keySteps: reel.keySteps,
                prompts: reel.prompts,
                tags: reel.tags,
                difficulty: reel.difficulty,
                estimatedTime: reel.estimatedTime,
                status: reel.status,
                userNotes: reel.userNotes,
                folderId: nil,
                folderName: nil,
                orgId: targetOrgId,
                mediaType: reel.mediaType,
                images: reel.images,
                isDuplicate: false,
                createdAt: now,
                updatedAt: now
            )
            await LocalVaultService.shared.addOrUpdateReel(copy)
            return copy
        }
    }

    public func copySavedPrompt(_ prompt: SavedPrompt, toOrganization targetOrgId: String?) async throws -> SavedPrompt {
        if isServerModeEnabled {
            throw ReelMindError.serverError(message: "Copying saved prompts to organization not supported in server mode yet.")
        } else {
            let existing = await LocalVaultService.shared.loadPrompts().filter { $0.orgId == targetOrgId && $0.id != prompt.id }
            if let dup = existing.first(where: { $0.title == prompt.title && $0.content == prompt.content }) {
                throw ReelMindError.serverError(message: "Este prompt ya existe en el espacio destino: «\(dup.title)».")
            }
            let now = ISO8601DateFormatter().string(from: Date())
            var copy = prompt
            copy = SavedPrompt(
                id: UUID().uuidString,
                title: prompt.title,
                content: prompt.content,
                englishContent: prompt.englishContent,
                category: prompt.category,
                tags: prompt.tags,
                orgId: targetOrgId,
                createdAt: now,
                updatedAt: now
            )
            await LocalVaultService.shared.addOrUpdatePrompt(copy)
            return copy
        }
    }

    public func optimizePrompt(prompt: String, targetModel: String) async throws -> [PromptVariation] {
        if isServerModeEnabled {
            let req = PromptOptimizeRequest(prompt: prompt, targetModel: targetModel)
            let res = try await APIClient.shared.optimizePrompt(request: req)
            return res.variations
        } else {
            return try await GeminiService.shared.optimizePrompt(prompt: prompt, targetModel: targetModel)
        }
    }

    public func askVault(question: String, orgId: String? = nil) async throws -> (answer: String, citations: [VaultCitation]) {
        let serverMode = isServerModeEnabled
        if serverMode {
            let res = try await APIClient.shared.askVault(question: question, orgId: orgId)
            AnalyticsService.shared.track(.askVaultUsed, metadata: ["mode": "server"])
            return (res.answer, res.citations)
        } else {
            let reels = await LocalVaultService.shared.loadReels()
            var context = ""
            var citations: [VaultCitation] = []
            for reel in reels {
                context += "Reel Title: \(reel.title)\nTools: \(reel.aiTools.joined(separator: ", "))\nSummary: \(reel.summary)\nPrompts: \(reel.prompts.joined(separator: " | "))\nSteps: \(reel.keySteps.joined(separator: "; "))\n\n"
                citations.append(VaultCitation(reelId: reel.id, title: reel.title, platform: reel.platform, tools: reel.aiTools))
            }
            let answer = try await GeminiService.shared.askVault(question: question, vaultContext: context)
            AnalyticsService.shared.track(.askVaultUsed, metadata: ["mode": "local"])
            return (answer, citations)
        }
    }

    // MARK: - Saved Prompts (Personal & Organization Sync)

    public func fetchSavedPrompts(
        orgId: String? = nil,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> [SavedPrompt] {
        try await activeStore.fetchSavedPrompts(orgId: orgId, limit: limit, offset: offset)
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await activeStore.createSavedPrompt(prompt)
    }

    public func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        try await activeStore.updateSavedPrompt(prompt)
    }

    public func deleteSavedPrompt(id: String) async throws {
        try await activeStore.deleteSavedPrompt(id: id)
    }

    public func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        // Route strictly through the active store seam, mirroring `analyzeReel` and `askVault`.
        // Server mode always wins over an on-device Gemini key so routing stays predictable.
        try await activeStore.analyzeAndTranslatePrompt(text, categories: categories)
    }

    // MARK: - Data Purge

    /// Wipes on-device vault data and, in server mode, deletes the remote account.
    /// UI-specific state (`AppLockService`, view-model fields) stays in `SettingsViewModel`.
    public func purgeAllData() async throws {
        let serverMode = isServerModeEnabled
        let hasToken = !(KeychainService.shared.get(key: "reelmind_api_token") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty

        let store = activeStore
        var remoteError: Error?
        do {
            try await store.purgeAllData(deleteRemoteAccount: serverMode && hasToken)
        } catch {
            // Even if remote account deletion fails, always wipe every local store.
            remoteError = error
        }
        if !store.isLocal {
            try? await localAdapter.purgeAllData(deleteRemoteAccount: false)
        }

        // Keychain secrets (current and legacy key names).
        for key in ["reelmind_api_token", "gemini_api_key", "reelmind_gemini_api_key"] {
            KeychainService.shared.delete(key: key)
        }

        OrganizationLogoStore.shared.purgeAllLogos()
        await MainActor.run {
            HiddenContentStore.shared.clearAll()
            ReviewPromptService.shared.reset()
        }

        let appGroupDefaults = UserDefaults.appGroup
        let keysToRemove = [
            "reelmind_server_url",
            "reelmind_use_server_mode",
            "gemini_model",
            "reelmind_custom_tools",
            "saved_prompt_categories_personal",
            "reelmind_hidden_reel_ids",
            "reelmind_blocked_authors",
            "reelmind_api_token",
            "gemini_api_key",
            "reelmind_gemini_api_key",
            "reelmind_selected_tab",
            "selectedTab",
            ReviewPromptService.milestonesDefaultsKey,
            ReviewPromptService.lastReviewRequestDefaultsKey
        ]
        for key in keysToRemove {
            appGroupDefaults.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        for defaults in [appGroupDefaults, UserDefaults.standard] {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("saved_prompt_categories_") {
                defaults.removeObject(forKey: key)
            }
        }

        // Reset CloudKit sync bookkeeping and delete private CloudKit data when enabled.
        await CloudKitSyncService.shared.purgeSyncState()

        URLCache.shared.removeAllCachedResponses()

        if let remoteError {
            throw remoteError
        }
    }
}
