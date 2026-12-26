import Foundation

public final class VaultRepository: Sendable {
    public static let shared = VaultRepository()

    private let localAdapter: any VaultStore
    private let remoteAdapter: any VaultStore
    private let modeProvider: @Sendable () -> Bool

    /// The single seam used by every vault operation. Resolves on every call so a
    /// runtime switch between standalone and server mode is picked up immediately.
    public var activeStore: any VaultStore {
        modeProvider() ? remoteAdapter : localAdapter
    }

    public init(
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

    public func fetchReels(folderId: String? = nil, orgId: String? = nil) async throws -> [Reel] {
        try await activeStore.fetchReels(orgId: orgId, folderId: folderId)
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
        if isServerModeEnabled {
            let res = try await APIClient.shared.askVault(question: question, orgId: orgId)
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
            return (answer, citations)
        }
    }

    // MARK: - Saved Prompts (Personal & Organization Sync)

    public func fetchSavedPrompts(orgId: String? = nil) async throws -> [SavedPrompt] {
        try await activeStore.fetchSavedPrompts(orgId: orgId)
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
        try await store.purgeAllData(deleteRemoteAccount: serverMode && hasToken)
        if !store.isLocal {
            try await localAdapter.purgeAllData(deleteRemoteAccount: false)
        }

        KeychainService.shared.delete(key: "reelmind_api_token")
        KeychainService.shared.delete(key: "gemini_api_key")

        OrganizationLogoStore.shared.purgeAllLogos()

        let appGroupDefaults = UserDefaults.appGroup
        for key in ["reelmind_server_url", "reelmind_use_server_mode", "gemini_model", "reelmind_custom_tools", "saved_prompt_categories_personal"] {
            appGroupDefaults.removeObject(forKey: key)
        }
        for key in appGroupDefaults.dictionaryRepresentation().keys where key.hasPrefix("saved_prompt_categories_") {
            appGroupDefaults.removeObject(forKey: key)
        }
        URLCache.shared.removeAllCachedResponses()
    }
}
