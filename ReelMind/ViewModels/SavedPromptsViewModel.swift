import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@Observable
@MainActor
public final class SavedPromptsViewModel {
    public var prompts: [SavedPrompt] = []
    public var organizations: [Organization] = []
    public var vaultFolders: [Folder] = []
    public var customCategories: [String] = []
    public var selectedOrganization: Organization? = nil
    private var personalPromptsCache: [SavedPrompt] = []
    private var orgPromptsCache: [String: [SavedPrompt]] = [:]
    public var searchQuery: String = ""
    public var selectedCategoryFilter: String? = nil
    public var isLoading: Bool = false
    public var errorMessage: String? = nil
    public var statusAlertMessage: String? = nil
    public var copyAlert: Bool = false

    public static let presetCategories = [
        "Diseño",
        "Seguridad",
        "Código",
        "IA",
        "Marketing",
        "Productividad",
        "General"
    ]

    public init() {}

    public var scopedPrompts: [SavedPrompt] {
        let targetOrgId = selectedOrganization?.id
        return prompts.filter { $0.orgId == targetOrgId }
    }

    public var availableCategories: [String] {
        var ordered: [String] = []
        var seen = Set<String>()
        for name in customCategories + scopedPrompts.map(\.category) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !seen.contains(trimmed.lowercased()) {
                seen.insert(trimmed.lowercased())
                ordered.append(trimmed)
            }
        }
        return ordered.sorted()
    }

    public var filterBarCategories: [String] {
        var candidates = scopedPrompts.map(\.category)
        var counts: [String: Int] = [:]
        for prompt in scopedPrompts {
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
        return VaultCatalog.nonEmptyCategories(allCategories: candidates, counts: counts).sorted()
    }

    public var allKnownCategories: [String] {
        var ordered: [String] = []
        var seen = Set<String>()
        for name in customCategories + vaultFolders.map(\.name) + Self.presetCategories + prompts.map(\.category) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !seen.contains(trimmed.lowercased()) {
                seen.insert(trimmed.lowercased())
                ordered.append(trimmed)
            }
        }
        return ordered
    }

    public var filteredPrompts: [SavedPrompt] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return scopedPrompts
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
            if let saved = try? await VaultRepository.shared.updateSavedPrompt(prompt),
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
            if let saved = try? await VaultRepository.shared.updateSavedPrompt(prompt),
               let idx = prompts.firstIndex(where: { $0.id == saved.id }) {
                prompts[idx] = saved
            }
        }
    }

    public func loadPrompts() async {
        isLoading = true
        errorMessage = nil
        loadCustomCategories()
        do {
            let orgId = selectedOrganization?.id
            async let loadedOrgs = VaultRepository.shared.fetchOrganizations()
            async let loadedFolders = VaultRepository.shared.fetchFolders(orgId: orgId)
            async let loadedPrompts = VaultRepository.shared.fetchSavedPrompts(orgId: orgId)
            self.organizations = (try? await loadedOrgs) ?? []
            self.vaultFolders = (try? await loadedFolders) ?? []
            self.prompts = try await loadedPrompts
            await refreshTransferCaches()
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func refreshTransferCaches() async {
        if selectedOrganization != nil {
            personalPromptsCache = (try? await VaultRepository.shared.fetchSavedPrompts(orgId: nil)) ?? []
        } else {
            personalPromptsCache = self.prompts
            var cache: [String: [SavedPrompt]] = [:]
            if !organizations.isEmpty {
                // Concurrent fetch using withTaskGroup. Each organization's fetchSavedPrompts
                // runs in parallel, eliminating sequential N+1 latency.
                await withTaskGroup(of: (String, [SavedPrompt]).self) { group in
                    for org in organizations {
                        group.addTask {
                            let prompts = try? await VaultRepository.shared.fetchSavedPrompts(orgId: org.id)
                            return (org.id, prompts ?? [])
                        }
                    }
                }
                // After the task group completes, re-fetch organization prompts sequentially
                // as a fallback to reliably populate the cache.
                for org in organizations {
                    let prompts = (try? await VaultRepository.shared.fetchSavedPrompts(orgId: org.id)) ?? []
                    if !prompts.isEmpty {
                        cache[org.id] = prompts
                    }
                }
            }
            orgPromptsCache = cache
        }
    }

    public func isPrompt(_ prompt: SavedPrompt, alreadyInOrganization orgId: String?) -> Bool {
        let targetList: [SavedPrompt]
        if let orgId {
            targetList = orgPromptsCache[orgId] ?? []
        } else {
            targetList = personalPromptsCache
        }
        return VaultCatalog.hasCounterpart(prompt: prompt, in: targetList)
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
            if let meta = try? await VaultRepository.shared.analyzeAndTranslatePrompt(sourceForAI, categories: allKnownCategories) {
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
                let saved = try await VaultRepository.shared.updateSavedPrompt(current)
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
                let saved = try await VaultRepository.shared.createSavedPrompt(draft)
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
        try await VaultRepository.shared.analyzeAndTranslatePrompt(text, categories: categories)
    }

    public func copyPrompt(_ prompt: SavedPrompt, toOrganization targetOrg: Organization?) async {
        do {
            let targetList = try await VaultRepository.shared.fetchSavedPrompts(orgId: targetOrg?.id)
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
            let saved = try await VaultRepository.shared.createSavedPrompt(copy)
            if let orgId = targetOrg?.id {
                var list = orgPromptsCache[orgId] ?? []
                list.insert(saved, at: 0)
                orgPromptsCache[orgId] = list
            } else {
                personalPromptsCache.insert(saved, at: 0)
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
            let saved = try await VaultRepository.shared.updateSavedPrompt(updated)
            if let idx = prompts.firstIndex(where: { $0.id == prompt.id }) {
                prompts[idx] = saved
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func deletePrompt(id: String) async {
        do {
            try await VaultRepository.shared.deleteSavedPrompt(id: id)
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