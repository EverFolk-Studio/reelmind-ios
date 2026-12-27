import Foundation
import Observation

@Observable
@MainActor
public final class ReelListViewModel {
    public static let defaultPageSize = 50

    public var reels: [Reel] = [] {
        didSet {
            recalculateAvailableTools()
            invalidateFilteredReelsCache()
        }
    }
    public var folders: [Folder] = [] {
        didSet {
            folderNamesById = Dictionary(
                folders.map { ($0.id, $0.name) },
                uniquingKeysWith: { _, latest in latest }
            )
        }
    }
    public var organizations: [Organization] = []
    public var selectedOrganization: Organization? = nil {
        didSet { invalidateFilteredReelsCache() }
    }
    public var selectedFolderId: String? = nil {
        didSet { invalidateFilteredReelsCache() }
    }
    public var selectedTool: String? = nil {
        didSet { invalidateFilteredReelsCache() }
    }
    public var searchQuery: String = "" {
        didSet { invalidateFilteredReelsCache() }
    }
    public var isLoading: Bool = false
    public var errorMessage: String? = nil
    public var statusAlertMessage: String? = nil
    public var isShowingNewOrgSheet: Bool = false
    public private(set) var availableTools: [String] = []
    public private(set) var hasMoreReels: Bool = false
    public private(set) var isLoadingMoreReels: Bool = false
    /// Bumped on every moderation action (hide/report/block) so observation-driven
    /// views recompute `filteredReels` even when `HiddenContentStore` changes.
    public private(set) var moderationRevision: Int = 0 {
        didSet { invalidateFilteredReelsCache() }
    }
    private var personalReelsCache: [Reel] = []
    private var personalReelURLIndex = VaultCatalog.ReelURLIndex()
    private var orgReelsCache: [String: [Reel]] = [:]
    private var orgReelURLIndices: [String: VaultCatalog.ReelURLIndex] = [:]

    @ObservationIgnored private var folderNamesById: [String: String] = [:]
    @ObservationIgnored private var cachedFilteredReels: [Reel]?
    @ObservationIgnored private var cachedFilteredReelsHiddenRevision: Int = -1
    @ObservationIgnored private var nextReelOffset: Int = 0
    /// Monotonic request-generation token. Any response whose generation does not
    /// match the latest load is discarded, so a slow earlier workspace can never
    /// overwrite a newer selection.
    @ObservationIgnored private var loadGeneration: Int = 0
    @ObservationIgnored private var inFlightLoadTask: Task<Void, Never>?

    private let repository: VaultRepository
    private let pageSize: Int
    private let analytics: AnalyticsService
    private let reviewPrompt: ReviewPromptService

    public init(
        repository: VaultRepository = .shared,
        pageSize: Int = defaultPageSize,
        analytics: AnalyticsService? = nil,
        reviewPrompt: ReviewPromptService? = nil
    ) {
        self.repository = repository
        self.pageSize = max(1, pageSize)
        self.analytics = analytics ?? .shared
        self.reviewPrompt = reviewPrompt ?? .shared
    }

    /// Called after a reel has been successfully analyzed and saved to the
    /// vault. Records the anonymous funnel success event and advances the
    /// review-prompt milestone counter.
    public func recordAnalyzedReelSaved() {
        analytics.track(.ingestSucceeded, metadata: ["surface": "vault"])
        reviewPrompt.recordPositiveMilestone()
    }

    private func invalidateFilteredReelsCache() {
        cachedFilteredReels = nil
        cachedFilteredReelsHiddenRevision = -1
    }

    /// Forces `filteredReels` to recompute after an external moderation change.
    public func refreshModerationState() {
        moderationRevision &+= 1
    }

    public func folderName(forId id: String?) -> String? {
        guard let id else { return nil }
        return folderNamesById[id]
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
        let hiddenStore = HiddenContentStore.shared
        let hiddenRevision = hiddenStore.revision
        if let cached = cachedFilteredReels, cachedFilteredReelsHiddenRevision == hiddenRevision {
            return cached
        }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hiddenIDs = hiddenStore.hiddenReelIDs()
        let blockedAuthors = hiddenStore.blockedAuthors
        let result = reels.filter { reel in
            if let folderId = selectedFolderId, reel.folderId != folderId {
                return false
            }
            if let tool = selectedTool, !reel.aiTools.contains(where: { $0.localizedCaseInsensitiveContains(tool) }) {
                return false
            }
            // Filter out hidden reels when an organization is selected (App Store Guideline 1.2)
            if selectedOrganization != nil && hiddenIDs.contains(reel.id) {
                return false
            }
            // Filter out all content from blocked authors (App Store Guideline 1.2)
            if let author = reel.author {
                let normalizedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !normalizedAuthor.isEmpty, blockedAuthors.contains(normalizedAuthor) {
                    return false
                }
            }
            if !trimmedQuery.isEmpty {
                return reel.title.localizedCaseInsensitiveContains(trimmedQuery)
                    || reel.summary.localizedCaseInsensitiveContains(trimmedQuery)
                    || reel.tags.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
                    || reel.prompts.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
            }
            return true
        }
        cachedFilteredReels = result
        cachedFilteredReelsHiddenRevision = hiddenRevision
        return result
    }

    public func loadData() async {
        // Cancel any in-flight load before starting the new generation so rapid
        // workspace/org switches never race each other.
        inFlightLoadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        hasMoreReels = false
        isLoadingMoreReels = false

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performLoad(generation: generation)
        }
        inFlightLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if generation == loadGeneration {
            inFlightLoadTask = nil
        }
    }

    private func performLoad(generation: Int) async {
        defer {
            // Only the latest generation owns `isLoading`; a cancelled stale load
            // must not flip the spinner off while the newer load is still running.
            if generation == loadGeneration {
                isLoading = false
            }
        }

        do {
            let orgId = selectedOrganization?.id
            let folderId = selectedFolderId
            let pageSize = self.pageSize
            async let fetchedReels = repository.fetchReels(
                folderId: folderId,
                orgId: orgId,
                limit: pageSize,
                offset: 0
            )
            async let fetchedFolders = repository.fetchFolders(orgId: orgId)
            async let fetchedOrgs = repository.fetchOrganizations()

            let reelsPage = try await fetchedReels
            let foldersPage = try await fetchedFolders
            let orgs = (try? await fetchedOrgs) ?? []

            guard generation == loadGeneration,
                  !Task.isCancelled,
                  orgId == selectedOrganization?.id,
                  folderId == selectedFolderId else { return }

            self.reels = reelsPage
            self.folders = foldersPage
            self.organizations = orgs
            self.nextReelOffset = reelsPage.count
            self.hasMoreReels = reelsPage.count >= pageSize
            await refreshReelTransferCaches(generation: generation)
        } catch is CancellationError {
            // Cancelled by a newer load: exit cleanly without surfacing an error.
            return
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            self.errorMessage = error.localizedDescription
        }
    }

    /// Loads the next page when the user scrolls near the end of the visible list.
    public func loadMoreReelsIfNeeded(currentItem reel: Reel) async {
        guard hasMoreReels, !isLoading, !isLoadingMoreReels else { return }
        let visible = filteredReels
        guard let index = visible.firstIndex(where: { $0.id == reel.id }) else { return }
        let prefetchThreshold = 5
        guard index >= max(visible.count - prefetchThreshold, 0) else { return }

        let generation = loadGeneration
        let folderId = selectedFolderId
        let orgId = selectedOrganization?.id
        let offset = nextReelOffset
        let pageSize = self.pageSize
        isLoadingMoreReels = true
        defer {
            if generation == loadGeneration {
                isLoadingMoreReels = false
            }
        }

        do {
            let page = try await repository.fetchReels(
                folderId: folderId,
                orgId: orgId,
                limit: pageSize,
                offset: offset
            )
            // Ignore stale responses if the scope, generation or task changed while awaiting.
            guard generation == loadGeneration,
                  !Task.isCancelled,
                  folderId == selectedFolderId,
                  orgId == selectedOrganization?.id else { return }
            nextReelOffset = offset + page.count
            if !page.isEmpty {
                let existingIds = Set(reels.map(\.id))
                let newItems = page.filter { !existingIds.contains($0.id) }
                if !newItems.isEmpty {
                    reels.append(contentsOf: newItems)
                }
            }
            hasMoreReels = page.count >= pageSize
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            self.errorMessage = error.localizedDescription
        }
    }

    private func refreshReelTransferCaches(generation: Int) async {
        if selectedOrganization != nil {
            let personalReels = (try? await repository.fetchReels(orgId: nil)) ?? []
            guard generation == loadGeneration, !Task.isCancelled else { return }
            personalReelsCache = personalReels
            personalReelURLIndex = VaultCatalog.ReelURLIndex(reels: personalReels)
        } else {
            let currentReels = self.reels
            personalReelsCache = currentReels
            personalReelURLIndex = VaultCatalog.ReelURLIndex(reels: currentReels)
            var cache: [String: [Reel]] = [:]
            let organizations = self.organizations
            if !organizations.isEmpty {
                // Fetch every organization's reels concurrently and consume the collected
                // results directly instead of re-fetching them sequentially afterwards.
                let repository = self.repository
                let fetched: [(String, [Reel])] = await withTaskGroup(of: (String, [Reel]).self) { group in
                    for org in organizations {
                        group.addTask {
                            if Task.isCancelled { return (org.id, []) }
                            let reels = (try? await repository.fetchReels(orgId: org.id)) ?? []
                            return (org.id, reels)
                        }
                    }
                    var collected: [(String, [Reel])] = []
                    collected.reserveCapacity(organizations.count)
                    for await result in group {
                        collected.append(result)
                    }
                    return collected
                }
                guard generation == loadGeneration, !Task.isCancelled else { return }
                for (orgId, reels) in fetched where !reels.isEmpty {
                    cache[orgId] = reels
                }
            }
            orgReelsCache = cache
            orgReelURLIndices = cache.mapValues { VaultCatalog.ReelURLIndex(reels: $0) }
        }
    }

    public func isReel(_ reel: Reel, alreadyInOrganization orgId: String?) -> Bool {
        if let orgId {
            return orgReelURLIndices[orgId]?.contains(reel) ?? false
        } else {
            return personalReelURLIndex.contains(reel)
        }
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
                orgReelURLIndices[orgId, default: VaultCatalog.ReelURLIndex()].insert(copied)
            } else {
                personalReelsCache.insert(copied, at: 0)
                personalReelURLIndex.insert(copied)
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
        let repository = self.repository
        let updatedReels = await withTaskGroup(of: Reel?.self) { group in
            for reel in affected {
                var next = reel.aiTools.map {
                    $0.caseInsensitiveCompare(cleanOld) == .orderedSame ? cleanNew : $0
                }
                // Deduplicate case-insensitively
                var seen = Set<String>()
                next = next.filter { seen.insert($0.lowercased()).inserted }
                group.addTask {
                    try? await repository.updateReel(id: reel.id, update: ReelUpdateRequest(aiTools: next))
                }
            }
            var updated: [Reel] = []
            updated.reserveCapacity(affected.count)
            for await result in group {
                if let result { updated.append(result) }
            }
            return updated
        }
        applyReelUpdates(updatedReels)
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
        let repository = self.repository
        let updatedReels = await withTaskGroup(of: Reel?.self) { group in
            for reel in affected {
                let next = reel.aiTools.filter { $0.caseInsensitiveCompare(clean) != .orderedSame }
                group.addTask {
                    try? await repository.updateReel(id: reel.id, update: ReelUpdateRequest(aiTools: next))
                }
            }
            var updated: [Reel] = []
            updated.reserveCapacity(affected.count)
            for await result in group {
                if let result { updated.append(result) }
            }
            return updated
        }
        applyReelUpdates(updatedReels)
        if selectedTool?.caseInsensitiveCompare(clean) == .orderedSame {
            selectedTool = nil
        }
    }

    /// Applies concurrently-fetched updates in place using an O(1) id→index map built
    /// after the awaits so any interleaved MainActor mutations are respected.
    private func applyReelUpdates(_ updatedReels: [Reel]) {
        guard !updatedReels.isEmpty else { return }
        var indexById: [String: Int] = [:]
        indexById.reserveCapacity(reels.count)
        for (index, reel) in reels.enumerated() {
            indexById[reel.id] = index
        }
        for updated in updatedReels {
            guard let index = indexById[updated.id],
                  reels.indices.contains(index),
                  reels[index].id == updated.id else { continue }
            reels[index] = updated
        }
    }
}