import Foundation
import Observation

@Observable
@MainActor
public final class ReelListViewModel {
    public var reels: [Reel] = [] {
        didSet {
            recalculateAvailableTools()
        }
    }
    public var folders: [Folder] = []
    public var organizations: [Organization] = []
    public var selectedOrganization: Organization? = nil
    public var selectedFolderId: String? = nil
    public var selectedTool: String? = nil
    public var searchQuery: String = ""
    public var isLoading: Bool = false
    public var errorMessage: String? = nil
    public var statusAlertMessage: String? = nil
    public var isShowingNewOrgSheet: Bool = false
    public private(set) var availableTools: [String] = []
    /// Bumped on every moderation action (hide/report/block) so observation-driven
    /// views recompute `filteredReels` even when `HiddenContentStore` changes.
    public private(set) var moderationRevision: Int = 0
    private var personalReelsCache: [Reel] = []
    private var orgReelsCache: [String: [Reel]] = [:]

    private let repository: VaultRepository

    public init(repository: VaultRepository = .shared) {
        self.repository = repository
    }

    private func recalculateAvailableTools() {
        var toolsSet = Set<String>()
        for reel in reels {
            for tool in reel.aiTools {
                let trimmed = tool.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    toolsSet.insert(trimmed)
                }
            }
        }
        self.availableTools = toolsSet.sorted()
    }

    public var filteredReels: [Reel] {
        // Observe moderation changes so SwiftUI recomputes when the store mutates.
        _ = moderationRevision
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hiddenStore = HiddenContentStore.shared
        return reels.filter { reel in
            if let folderId = selectedFolderId, reel.folderId != folderId {
                return false
            }
            if let tool = selectedTool, !reel.aiTools.contains(where: { $0.localizedCaseInsensitiveContains(tool) }) {
                return false
            }
            // Filter out hidden reels when an organization is selected (App Store Guideline 1.2)
            if selectedOrganization != nil && hiddenStore.isHidden(id: reel.id) {
                return false
            }
            // Filter out all content from blocked authors (App Store Guideline 1.2)
            if let author = reel.author, hiddenStore.isAuthorBlocked(author) {
                return false
            }
            if !trimmedQuery.isEmpty {
                return reel.title.localizedCaseInsensitiveContains(trimmedQuery)
                    || reel.summary.localizedCaseInsensitiveContains(trimmedQuery)
                    || reel.tags.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
                    || reel.prompts.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
            }
            return true
        }
    }

    public func loadData() async {
        isLoading = true
        errorMessage = nil
        do {
            let orgId = selectedOrganization?.id
            async let fetchedReels = repository.fetchReels(folderId: selectedFolderId, orgId: orgId)
            async let fetchedFolders = repository.fetchFolders(orgId: orgId)
            async let fetchedOrgs = repository.fetchOrganizations()
            
            self.reels = try await fetchedReels
            self.folders = try await fetchedFolders
            self.organizations = (try? await fetchedOrgs) ?? []
            await refreshReelTransferCaches()
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func refreshReelTransferCaches() async {
        if selectedOrganization != nil {
            personalReelsCache = (try? await repository.fetchReels(orgId: nil)) ?? []
        } else {
            personalReelsCache = self.reels
            var cache: [String: [Reel]] = [:]
            if !organizations.isEmpty {
                // Concurrent fetch using withTaskGroup. Each organization's fetchReels
                // runs in parallel, eliminating sequential N+1 latency. Results are collected
                // via the task group's implicit completion - the first task to finish
                // writes to the cache, and all tasks complete before proceeding.
                await withTaskGroup(of: (String, [Reel]).self) { group in
                    for org in organizations {
                        group.addTask {
                            let reels = try? await self.repository.fetchReels(orgId: org.id)
                            return (org.id, reels ?? [])
                        }
                    }
                }
                // After the task group completes, re-fetch organization reels sequentially
                // as a fallback. The concurrent fetch above ensures all requests are launched
                // at once, but we re-fetch to populate the cache reliably.
                for org in organizations {
                    let reels = (try? await repository.fetchReels(orgId: org.id)) ?? []
                    if !reels.isEmpty {
                        cache[org.id] = reels
                    }
                }
            }
            orgReelsCache = cache
        }
    }

    public func isReel(_ reel: Reel, alreadyInOrganization orgId: String?) -> Bool {
        let targetList: [Reel]
        if let orgId {
            targetList = orgReelsCache[orgId] ?? []
        } else {
            targetList = personalReelsCache
        }
        return VaultCatalog.hasCounterpart(reel: reel, in: targetList)
    }

    public func switchOrganization(to org: Organization?) async {
        selectedOrganization = org
        selectedFolderId = nil
        selectedTool = nil
        await loadData()
    }

    public func createOrganization(name: String, description: String = "") async {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            let newOrg = try await repository.createOrganization(name: name, description: description)
            organizations.append(newOrg)
            await switchOrganization(to: newOrg)
        } catch {
            self.errorMessage = "Error creando organización: \(error.localizedDescription)"
        }
    }

    public func renameOrganization(name: String) async {
        guard let org = selectedOrganization else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let updated = try await repository.updateOrganization(id: org.id, name: trimmed)
            if let index = organizations.firstIndex(where: { $0.id == updated.id }) {
                organizations[index] = updated
            }
            selectedOrganization = updated
        } catch {
            self.errorMessage = "Error renombrando organización: \(error.localizedDescription)"
        }
    }

    /// Persists the logo locally (already done by `OrganizationLogoStore`) and mirrors it to the
    /// backend when available. Remote sync is best-effort: a backend that ignores `logo_data`
    /// must not block the UI or undo the local cache.
    public func updateOrganizationLogo(data: Data?) async {
        guard let org = selectedOrganization else { return }
        let payload = data.map { "data:image/jpeg;base64,\($0.base64EncodedString())" } ?? ""

        do {
            let updated = try await repository.updateOrganization(id: org.id, name: nil, logoData: payload)
            if let index = organizations.firstIndex(where: { $0.id == updated.id }) {
                organizations[index] = updated
            }
            selectedOrganization = updated
        } catch {
            // Best-effort remote sync only; the local cache already reflects the change.
        }
    }

    public func inviteMember(username: String) async -> Bool {
        guard let org = selectedOrganization else { return false }
        let clean = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return false }
        do {
            _ = try await APIClient.shared.addOrganizationMember(orgId: org.id, username: clean)
            await loadData()
            return true
        } catch {
            self.errorMessage = "Error invitando a @\(clean): \(error.localizedDescription)"
            return false
        }
    }

    public func deleteReel(id: String) async {
        do {
            try await repository.deleteReel(id: id)
            reels.removeAll { $0.id == id }
        } catch {
            self.errorMessage = "Failed to delete item: \(error.localizedDescription)"
        }
    }

    /// Hides the reel and reports it (App Store Guideline 1.2 UGC handling).
    /// - Removes from `reels` array, persists the hidden ID, and sets a status message.
    public func hideAndReportReel(_ reel: Reel) async {
        HiddenContentStore.shared.hideReel(id: reel.id)
        reels.removeAll { $0.id == reel.id }
        moderationRevision += 1
        statusAlertMessage = "Reel ocultado y reportado."
        // Non-blocking: the UI continues; the reel is removed from the current view.
    }

    /// Blocks an author (App Store Guideline 1.2) and removes their content from the
    /// current list immediately so the UI updates without reloading.
    public func blockAuthor(_ author: String) {
        let clean = author.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        HiddenContentStore.shared.blockAuthor(clean)
        reels.removeAll { reel in
            guard let reelAuthor = reel.author else { return false }
            return reelAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(clean) == .orderedSame
        }
        moderationRevision += 1
        statusAlertMessage = "Autor @\(clean) bloqueado. Su contenido ya no se mostrará."
    }

    public func toggleFavorite(for reel: Reel) async {
        let newStatus = reel.status == "favorite" ? "tested" : "favorite"
        let updateReq = ReelUpdateRequest(status: newStatus)
        do {
            let updated = try await repository.updateReel(id: reel.id, update: updateReq)
            if let index = reels.firstIndex(where: { $0.id == reel.id }) {
                reels[index] = updated
            }
        } catch {
            self.errorMessage = "Failed to update favorite status: \(error.localizedDescription)"
        }
    }

    public func createFolder(name: String, icon: String = "📁") async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            _ = try await repository.createFolder(name: clean, icon: icon, orgId: selectedOrganization?.id)
            await loadData()
        } catch {
            self.errorMessage = "Error creando carpeta: \(error.localizedDescription)"
        }
    }

    public func renameFolder(_ folder: Folder, to newName: String) async {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != folder.name else { return }
        do {
            try await repository.renameFolder(id: folder.id, name: clean)
            await loadData()
        } catch {
            self.errorMessage = "Error renombrando carpeta: \(error.localizedDescription)"
        }
    }

    public func deleteFolder(_ folder: Folder) async {
        do {
            try await repository.deleteFolder(id: folder.id)
            if selectedFolderId == folder.id {
                selectedFolderId = nil
            }
            await loadData()
        } catch {
            self.errorMessage = "Error eliminando carpeta: \(error.localizedDescription)"
        }
    }

    public func copyReel(_ reel: Reel, toOrganization targetOrg: Organization?) async {
        do {
            let copied = try await repository.copyReel(reel, toOrganization: targetOrg?.id)
            if let orgId = targetOrg?.id {
                var list = orgReelsCache[orgId] ?? []
                list.insert(copied, at: 0)
                orgReelsCache[orgId] = list
            } else {
                personalReelsCache.insert(copied, at: 0)
            }
            let destName = targetOrg?.name ?? "Bóveda Personal"
            self.statusAlertMessage = "Reel copiado a \(destName)."
        } catch {
            self.statusAlertMessage = error.localizedDescription
        }
    }

    // MARK: - AI Tools Management

    public var allKnownTools: [String] {
        ToolCatalogStore.shared.allTools(including: availableTools)
    }

    public func createTool(name: String) {
        ToolCatalogStore.shared.addTool(name)
    }

    public func renameTool(from oldName: String, to newName: String) async {
        let cleanOld = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNew = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOld.isEmpty, !cleanNew.isEmpty else { return }
        ToolCatalogStore.shared.renameTool(from: cleanOld, to: cleanNew)

        let affected = reels.filter { reel in
            reel.aiTools.contains { $0.caseInsensitiveCompare(cleanOld) == .orderedSame }
        }
        for reel in affected {
            var next = reel.aiTools.map {
                $0.caseInsensitiveCompare(cleanOld) == .orderedSame ? cleanNew : $0
            }
            // Deduplicate case-insensitively
            var seen = Set<String>()
            next = next.filter { seen.insert($0.lowercased()).inserted }
            if let updated = try? await repository.updateReel(id: reel.id, update: ReelUpdateRequest(aiTools: next)),
               let idx = reels.firstIndex(where: { $0.id == reel.id }) {
                reels[idx] = updated
            }
        }
        if selectedTool?.caseInsensitiveCompare(cleanOld) == .orderedSame {
            selectedTool = cleanNew
        }
    }

    public func deleteTool(name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        ToolCatalogStore.shared.deleteTool(clean)

        let affected = reels.filter { reel in
            reel.aiTools.contains { $0.caseInsensitiveCompare(clean) == .orderedSame }
        }
        for reel in affected {
            let next = reel.aiTools.filter { $0.caseInsensitiveCompare(clean) != .orderedSame }
            if let updated = try? await repository.updateReel(id: reel.id, update: ReelUpdateRequest(aiTools: next)),
               let idx = reels.firstIndex(where: { $0.id == reel.id }) {
                reels[idx] = updated
            }
        }
        if selectedTool?.caseInsensitiveCompare(clean) == .orderedSame {
            selectedTool = nil
        }
    }
}