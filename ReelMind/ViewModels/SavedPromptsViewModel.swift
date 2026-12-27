import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@Observable
@MainActor
public final class SavedPromptsViewModel {
    public static let defaultPageSize = 50

    public static let presetCategories = [
        "Diseño",
        "Seguridad",
        "Código",
        "IA",
        "Marketing",
        "Productividad",
        "General"
    ]

    public var prompts: [SavedPrompt] = [] {
        didSet { invalidateContentCaches() }
    }
    public var organizations: [Organization] = []
    public var vaultFolders: [Folder] = [] {
        didSet { cachedAllKnownCategories = nil }
    }
    public var customCategories: [String] = [] {
        didSet {
            cachedAvailableCategories = nil
            cachedAllKnownCategories = nil
        }
    }
    public var selectedOrganization: Organization? = nil {
        didSet { invalidateContentCaches() }
    }
    public var searchQuery: String = "" {
        didSet {
            if oldValue != searchQuery { cachedFilteredPrompts = nil }
        }
    }
    public var selectedCategoryFilter: String? = nil {
        didSet {
            if oldValue != selectedCategoryFilter {
                cachedFilteredPrompts = nil
                cachedFilterBarCategories = nil
            }
        }
    }
    public var isLoading: Bool = false
    public var errorMessage: String? = nil
    public var statusAlertMessage: String? = nil
    public var copyAlert: Bool = false
    public private(set) var hasMorePrompts: Bool = false
    public private(set) var isLoadingMorePrompts: Bool = false

    @ObservationIgnored private var personalPromptsCache: [SavedPrompt] = []
    @ObservationIgnored private var personalPromptIndex = VaultCatalog.PromptKeyIndex()
    @ObservationIgnored private var orgPromptsCache: [String: [SavedPrompt]] = [:]
    @ObservationIgnored private var orgPromptIndices: [String: VaultCatalog.PromptKeyIndex] = [:]
    @ObservationIgnored private var cachedScopedPrompts: [SavedPrompt]?
    @ObservationIgnored private var cachedFilteredPrompts: [SavedPrompt]?
    @ObservationIgnored private var cachedAvailableCategories: [String]?
    @ObservationIgnored private var cachedFilterBarCategories: [String]?
    @ObservationIgnored private var cachedAllKnownCategories: [String]?
    @ObservationIgnored private var nextPromptOffset: Int = 0
    @ObservationIgnored private var dataGeneration: Int = 0

    private let repository: VaultRepository
    private let pageSize: Int

    public init(repository: VaultRepository = .shared, pageSize: Int = defaultPageSize) {
        self.repository = repository
        self.pageSize = max(1, pageSize)
    }

    private func invalidateContentCaches() {
        cachedScopedPrompts = nil
        cachedFilteredPrompts = nil
        cachedAvailableCategories = nil
        cachedFilterBarCategories = nil
        cachedAllKnownCategories = nil
    }

    public var scopedPrompts: [SavedPrompt] {
        if let cached = cachedScopedPrompts { return cached }
        let targetOrgId = selectedOrganization?.id
        let result = prompts.filter { $0.orgId == targetOrgId }
        cachedScopedPrompts = result
        return result
    }

    public var availableCategories: [String] {
        if let cached = cachedAvailableCategories { return cached }
        var ordered: [String] = []
        var seen = Set<String>()
        for name in customCategories + scopedPrompts.map(\.category) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !seen.contains(trimmed.lowercased()) {
                seen.insert(trimmed.lowercased())
                ordered.append(trimmed)
            }
        }
        let result = ordered.sorted()
        cachedAvailableCategories = result
        return result
    }

    public var filterBarCategories: [String] {
        if let cached = cachedFilterBarCategories { return cached }
        let scoped = scopedPrompts
        var candidates = scoped.map(\.category)
        var counts: [String: Int] = [:]
        for prompt in scoped {
            let key = prompt.category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            counts[key, default: 0] += 1
        }
        // Keep the active filter visible even if its last prompt was removed.
        if let active = selectedCategoryFilter {
            candidates.append(active)
            let key = active.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                counts[key, default: 0] += 1
            }
        }
        let result = VaultCatalog.nonEmptyCategories(allCategories: candidates, counts: counts).sorted()
        cachedFilterBarCategories = result
        return result
    }

    public var allKnownCategories: [String] {
        if let cached = cachedAllKnownCategories { return cached }
        var ordered: [String] = []
        var seen = Set<String>()
        for name in customCategories + vaultFolders.map(\.name) + Self.presetCategories + prompts.map(\.category) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !seen.contains(trimmed.lowercased()) {
                seen.insert(trimmed.lowercased())
                ordered.append(trimmed)
            }
        }
        cachedAllKnownCategories = ordered
        return ordered
    }

    public var filteredPrompts: [SavedPrompt] {
        if let cached = cachedFilteredPrompts { return cached }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = scopedPrompts
            .filter { prompt in
                if let category = selectedCategoryFilter,
                   prompt.category.caseInsensitiveCompare(category) != .orderedSame {
                    return false
                }
                if !query.isEmpty {
                    return prompt.title.localizedCaseInsensitiveContains(query)
                        || prompt.content.localizedCaseInsensitiveContains(query)
                        || prompt.category.localizedCaseInsensitiveContains(query)
                        || prompt.targetModel.localizedCaseInsensitiveContains(query)
                        || prompt.tags.contains { $0.localizedCaseInsensitiveContains(query) }
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.isFavorite != rhs.isFavorite {
                    return lhs.isFavorite && !rhs.isFavorite
                }
                return lhs.updatedAt > rhs.updatedAt
            }
        cachedFilteredPrompts = result
        return result
    }

    private var customCategoriesKey: String {
        let scope = selectedOrganization?.id ?? "personal"
        return "reelmind_prompt_categories_\(scope)"
    }

    private func loadCustomCategories() {
        customCategories = UserDefaults.appGroup.stringArray(forKey: customCategoriesKey) ?? []
    }

    private func saveCustomCategories() {
        UserDefaults.appGroup.set(customCategories, forKey: customCategoriesKey)
    }

    public func createCategory(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !customCategories.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            customCategories.append(trimmed)
            saveCustomCategories()
        }
    }

    public func renameCategory(from oldName: String, to newName: String) async {
        let cleanOld = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNew = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOld.isEmpty, !cleanNew.isEmpty, cleanOld != cleanNew else { return }

        if let idx = customCategories.firstIndex(where: { $0.caseInsensitiveCompare(cleanOld) == .orderedSame }) {
            customCategories[idx] = cleanNew
        } else if !customCategories.contains(where: { $0.caseInsensitiveCompare(cleanNew) == .orderedSame }) {
            customCategories.append(cleanNew)
        }
        saveCustomCategories()

        if selectedCategoryFilter?.caseInsensitiveCompare(cleanOld) == .orderedSame {
            selectedCategoryFilter = cleanNew
        }

        let affected = scopedPrompts.filter { $0.category.caseInsensitiveCompare(cleanOld) == .orderedSame }
        for var prompt in affected {
            prompt.category = cleanNew
            prompt.updatedAt = ISO8601DateFormatter().string(from: Date())
            if let saved = try? await repository.updateSavedPrompt(prompt),
               let idx = prompts.firstIndex(where: { $0.id == saved.id }) {
                prompts[idx] = saved
            }
        }
    }

    public func deleteCategory(name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customCategories.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        saveCustomCategories()
        if selectedCategoryFilter?.caseInsensitiveCompare(clean) == .orderedSame {
            selectedCategoryFilter = nil
        }

        let affected = scopedPrompts.filter { $0.category.caseInsensitiveCompare(clean) == .orderedSame }
        for var prompt in affected {
            prompt.category = "General"
            prompt.updatedAt = ISO8601DateFormatter().string(from: Date())
            if let saved = try? await repository.updateSavedPrompt(prompt),
               let idx = prompts.firstIndex(where: { $0.id == saved.id }) {
                prompts[idx] = saved
            }
        }
    }

    public func loadPrompts() async {
        isLoading = true
        errorMessage = nil
        hasMorePrompts = false
        isLoadingMorePrompts = false
        dataGeneration &+= 1
        loadCustomCategories()
        do {
            let orgId = selectedOrganization?.id
            let pageSize = self.pageSize
            async let loadedOrgs = repository.fetchOrganizations()
            async let loadedFolders = repository.fetchFolders(orgId: orgId)
            async let loadedPrompts = repository.fetchSavedPrompts(orgId: orgId, limit: pageSize, offset: 0)
            self.organizations = (try? await loadedOrgs) ?? []
            self.vaultFolders = (try? await loadedFolders) ?? []
            let promptsPage = try await loadedPrompts
            self.prompts = promptsPage
            self.nextPromptOffset = promptsPage.count
            self.hasMorePrompts = promptsPage.count >= pageSize
            await refreshTransferCaches()
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Loads the next page when the user scrolls near the end of the visible list.
    public func loadMorePromptsIfNeeded(currentItem prompt: SavedPrompt) async {
        guard hasMorePrompts, !isLoading, !isLoadingMorePrompts else { return }
        let visible = filteredPrompts
        guard let index = visible.firstIndex(where: { $0.id == prompt.id }) else { return }
        let prefetchThreshold = 5
        guard index >= max(visible.count - prefetchThreshold, 0) else { return }

        isLoadingMorePrompts = true
        defer { isLoadingMorePrompts = false }

        let generation = dataGeneration
        let orgId = selectedOrganization?.id
        let offset = nextPromptOffset
        let pageSize = self.pageSize
        do {
            let page = try await repository.fetchSavedPrompts(orgId: orgId, limit: pageSize, offset: offset)
            guard generation == dataGeneration, orgId == selectedOrganization?.id else { return }
            nextPromptOffset = offset + page.count
            if !page.isEmpty {
                let existingIds = Set(prompts.map(\.id))
                let newItems = page.filter { !existingIds.contains($0.id) }
                if !newItems.isEmpty {
                    prompts.append(contentsOf: newItems)
                }
            }
            hasMorePrompts = page.count >= pageSize
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    private func refreshTransferCaches() async {
        if selectedOrganization != nil {
            let personalPrompts = (try? await repository.fetchSavedPrompts(orgId: nil)) ?? []
            personalPromptsCache = personalPrompts
            personalPromptIndex = VaultCatalog.PromptKeyIndex(prompts: personalPrompts)
        } else {
            personalPromptsCache = self.prompts
            personalPromptIndex = VaultCatalog.PromptKeyIndex(prompts: self.prompts)
            var cache: [String: [SavedPrompt]] = [:]
            if !organizations.isEmpty {
                // Fetch every organization's prompts concurrently and consume the collected
                // results directly instead of re-fetching them sequentially afterwards.
                let organizations = self.organizations
                let repository = self.repository
                let fetched: [(String, [SavedPrompt])] = await withTaskGroup(of: (String, [SavedPrompt]).self) { group in
                    for org in organizations {
                        group.addTask {
                            let prompts = (try? await repository.fetchSavedPrompts(orgId: org.id)) ?? []
                            return (org.id, prompts)
                        }
                    }
                    var collected: [(String, [SavedPrompt])] = []
                    collected.reserveCapacity(organizations.count)
                    for await result in group {
                        collected.append(result)
                    }
                    return collected
                }
                for (orgId, prompts) in fetched where !prompts.isEmpty {
                    cache[orgId] = prompts
                }
            }
            orgPromptsCache = cache
            orgPromptIndices = cache.mapValues { VaultCatalog.PromptKeyIndex(prompts: $0) }
        }
    }

    public func isPrompt(_ prompt: SavedPrompt, alreadyInOrganization orgId: String?) -> Bool {
        if let orgId {
            return orgPromptIndices[orgId]?.contains(prompt) ?? false
        } else {
            return personalPromptIndex.contains(prompt)
        }
    }

    public func isPromptInAllOrganizations(_ prompt: SavedPrompt) -> Bool {
        guard !organizations.isEmpty else { return false }
        return organizations.allSatisfy { isPrompt(prompt, alreadyInOrganization: $0.id) }
    }

    public func switchOrganization(to org: Organization?) async {
        selectedOrganization = org
        selectedCategoryFilter = nil
        await loadPrompts()
    }

    public static func fallbackTitle(from content: String) -> String {
        let words = content
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .prefix(6)
        let joined = words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
        if joined.isEmpty { return "Prompt guardado" }
        return joined.count > 44 ? String(joined.prefix(44)).trimmingCharacters(in: .whitespaces) + "…" : joined
    }

    public func findDuplicate(
        title: String,
        content: String,
        englishContent: String,
        in list: [SavedPrompt],
        excludingId: String? = nil
    ) -> SavedPrompt? {
        let candidate = SavedPrompt(title: title, content: content, englishContent: englishContent)
        return VaultCatalog.firstDuplicatePrompt(of: candidate, in: list, excludingId: excludingId)
    }

    @discardableResult
    public func savePrompt(
        existing: SavedPrompt? = nil,
        title: String,
        content: String,
        englishContent: String = "",
        targetModel: String,
        category: String,
        tagsText: String
    ) async -> Bool {
        var cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanEnglish = englishContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanContent.isEmpty || !cleanEnglish.isEmpty else { return false }

        if existing == nil,
           let dup = findDuplicate(title: title, content: cleanContent, englishContent: cleanEnglish, in: scopedPrompts) {
            self.statusAlertMessage = "Este prompt ya está guardado en este espacio («\(dup.title)»). No se ha duplicado."
            return false
        }

        var cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceForAI = cleanContent.isEmpty ? cleanEnglish : cleanContent

        if cleanTitle.isEmpty || cleanContent.isEmpty {
            if let meta = try? await repository.analyzeAndTranslatePrompt(sourceForAI, categories: allKnownCategories) {
                if cleanTitle.isEmpty && !meta.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    cleanTitle = meta.title.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if cleanContent.isEmpty, let es = meta.spanish_content?.trimmingCharacters(in: .whitespacesAndNewlines), !es.isEmpty {
                    cleanContent = es
                }
                if cleanEnglish.isEmpty && !meta.english_content.isEmpty {
                    cleanEnglish = meta.english_content.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if (cleanCategory.isEmpty || cleanCategory == "General") && !meta.category.isEmpty {
                    cleanCategory = meta.category.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if cleanContent.isEmpty {
                cleanContent = cleanEnglish
            }
            if cleanTitle.isEmpty {
                cleanTitle = Self.fallbackTitle(from: cleanContent)
            }
        }

        if existing == nil,
           let dup = findDuplicate(title: cleanTitle, content: cleanContent, englishContent: cleanEnglish, in: scopedPrompts) {
            self.statusAlertMessage = "Este prompt ya está guardado en este espacio («\(dup.title)»). No se ha duplicado."
            return false
        }

        let finalCategory = cleanCategory.isEmpty ? "General" : cleanCategory

        let parsedTags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        let now = ISO8601DateFormatter().string(from: Date())
        errorMessage = nil
        do {
            if var current = existing {
                current.title = cleanTitle
                current.content = cleanContent
                current.englishContent = cleanEnglish
                current.targetModel = targetModel
                current.category = finalCategory
                current.tags = parsedTags
                current.updatedAt = now
                let saved = try await repository.updateSavedPrompt(current)
                if let idx = prompts.firstIndex(where: { $0.id == saved.id }) {
                    prompts[idx] = saved
                }
            } else {
                let draft = SavedPrompt(
                    title: cleanTitle,
                    content: cleanContent,
                    englishContent: cleanEnglish,
                    targetModel: targetModel,
                    category: finalCategory,
                    tags: parsedTags,
                    orgId: selectedOrganization?.id,
                    createdAt: now,
                    updatedAt: now
                )
                let saved = try await repository.createSavedPrompt(draft)
                prompts.insert(saved, at: 0)
            }
            return true
        } catch {
            self.errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - AI Prompt Enrichment

    /// Auto-title, categorize and translate a prompt through the vault's AI pipeline.
    /// Keeps `VaultRepository` access inside the view model so views never call it directly.
    public func analyzeAndTranslate(
        text: String,
        categories: [String]
    ) async throws -> GeminiService.PromptAutoMetadata {
        try await repository.analyzeAndTranslatePrompt(text, categories: categories)
    }

    public func copyPrompt(_ prompt: SavedPrompt, toOrganization targetOrg: Organization?) async {
        do {
            let targetList = try await repository.fetchSavedPrompts(orgId: targetOrg?.id)
            if let dup = findDuplicate(title: prompt.title, content: prompt.content, englishContent: prompt.englishContent, in: targetList) {
                let destName = targetOrg?.name ?? "Bóveda Personal"
                self.statusAlertMessage = "Este prompt ya existe en \(destName) («\(dup.title)»). No se ha duplicado."
                return
            }
            let now = ISO8601DateFormatter().string(from: Date())
            let copy = SavedPrompt(
                title: prompt.title,
                content: prompt.content,
                englishContent: prompt.englishContent,
                targetModel: prompt.targetModel,
                category: prompt.category,
                tags: prompt.tags,
                isFavorite: prompt.isFavorite,
                orgId: targetOrg?.id,
                createdAt: now,
                updatedAt: now
            )
            let saved = try await repository.createSavedPrompt(copy)
            if let orgId = targetOrg?.id {
                var list = orgPromptsCache[orgId] ?? []
                list.insert(saved, at: 0)
                orgPromptsCache[orgId] = list
                orgPromptIndices[orgId, default: VaultCatalog.PromptKeyIndex()].insert(saved)
            } else {
                personalPromptsCache.insert(saved, at: 0)
                personalPromptIndex.insert(saved)
            }
            if targetOrg?.id == selectedOrganization?.id {
                prompts.insert(saved, at: 0)
            }
            let destName = targetOrg?.name ?? "Bóveda Personal"
            self.statusAlertMessage = "Prompt copiado a \(destName)."
        } catch {
            self.statusAlertMessage = error.localizedDescription
        }
    }

    public func toggleFavorite(for prompt: SavedPrompt) async {
        var updated = prompt
        updated.isFavorite.toggle()
        updated.updatedAt = ISO8601DateFormatter().string(from: Date())
        do {
            let saved = try await repository.updateSavedPrompt(updated)
            if let idx = prompts.firstIndex(where: { $0.id == prompt.id }) {
                prompts[idx] = saved
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func deletePrompt(id: String) async {
        do {
            try await repository.deleteSavedPrompt(id: id)
            prompts.removeAll { $0.id == id }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func copyPrompt(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(120)
            ]
        )
        copyAlert = true
    }
}