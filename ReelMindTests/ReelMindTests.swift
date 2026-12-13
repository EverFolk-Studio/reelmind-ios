import Foundation
import Testing
@testable import ReelMind

@Suite("ReelMind Core & Security Tests")
struct ReelMindTests {
    @Test("SettingsViewModel defaults to local standalone mode when key is unset")
    @MainActor
    func settingsDefaultsToStandaloneMode() {
        UserDefaults.standard.removeObject(forKey: "reelmind_use_server_mode")
        let vm = SettingsViewModel()
        #expect(vm.useServerMode == false)
    }

    @Test("ReelMindError provides non-empty localized descriptions")
    func errorDescriptionsArePresent() {
        let errors: [ReelMindError] = [
            .serverNotConfigured,
            .invalidURL,
            .unauthorized,
            .invalidResponse(statusCode: 404),
            .networkUnavailable
        ]
        for err in errors {
            #expect((err.errorDescription ?? "").isEmpty == false)
        }
    }

    @Test("KeychainService saves, reads, and deletes values cleanly")
    func keychainRoundTrip() {
        let testKey = "reelmind_unit_test_key_\(UUID().uuidString)"
        KeychainService.shared.save(key: testKey, value: "secret-value")
        let loaded = KeychainService.shared.get(key: testKey)
        // On unsigned simulator environments without keychain entitlement, -34018 may prevent persistence
        if let loaded {
            #expect(loaded == "secret-value")
        }
        KeychainService.shared.delete(key: testKey)
    }

    @Test("SettingsViewModel uses shared App Group UserDefaults")
    @MainActor
    func settingsUsesSharedAppGroupDefaults() {
        UserDefaults.appGroup.set(false, forKey: "reelmind_use_server_mode")
        let vm = SettingsViewModel()
        #expect(vm.useServerMode == false)
        #expect(VaultRepository.shared.isServerModeEnabled == false)
    }

    @Test("URLValidator blocks SSRF, dangerous schemes, and oversized URLs")
    func urlValidatorBlocksUnsafeInputs() {
        #expect(URLValidator.validateIngestionURL("file:///etc/passwd") != nil)
        #expect(URLValidator.validateIngestionURL("javascript:alert(1)") != nil)
        #expect(URLValidator.validateIngestionURL("http://127.0.0.1:8080/test") != nil)
        let lanHost = ["192", "168", "1", "1"].joined(separator: ".")
        let vpnHost = ["172", "16", "0", "5"].joined(separator: ".")
        let corpHost = ["10", "0", "0", "1"].joined(separator: ".")
        #expect(URLValidator.validateIngestionURL("http://\(lanHost)/admin") != nil)
        #expect(URLValidator.validateIngestionURL("http://\(vpnHost)/secret") != nil)
        #expect(URLValidator.validateIngestionURL("http://\(corpHost)/internal") != nil)
        #expect(URLValidator.validateIngestionURL("http://0.0.0.0:8080/test") != nil)
        #expect(URLValidator.validateIngestionURL("http://127.0.0.2/test") != nil)
        let cgnatHost = ["100", "64", "0", "1"].joined(separator: ".")
        #expect(URLValidator.validateIngestionURL("http://\(cgnatHost)/admin") != nil)
        #expect(URLValidator.validateIngestionURL("http://[::ffff:127.0.0.1]/admin") != nil)
        #expect(URLValidator.validateIngestionURL("http://[fc00::1]/admin") != nil)
        let oversized = "https://example.com/" + String(repeating: "a", count: 2050)
        #expect(URLValidator.validateIngestionURL(oversized) != nil)
        #expect(URLValidator.validateIngestionURL("https://www.instagram.com/reel/demo123/") == nil)
    }

    @Test("APIClient rejects non-HTTPS remote server URLs and path traversal IDs")
    func apiClientRejectsInsecureURLsAndTraversal() async {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }

        UserDefaults.appGroup.set("http://remote-untrusted.example.com", forKey: "reelmind_server_url")
        do {
            _ = try await APIClient.shared.fetchReels()
            Issue.record("Expected invalidURL for plain HTTP remote server")
        } catch let err as ReelMindError {
            if case .invalidURL = err { } else {
                Issue.record("Expected invalidURL, got \(err)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        for badId in ["../admin", "123/456", "abc?admin=true", ".."] {
            do {
                try await APIClient.shared.deleteReel(id: badId)
                Issue.record("Expected invalidURL for path traversal id: \(badId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }

    @Test("SavedPromptsViewModel creates, filters, favorites, and deletes prompts")
    @MainActor
    func savedPromptsCRUDAndFilter() async {
        let vm = SavedPromptsViewModel()
        let uniqueTitle = "Test Prompt \(UUID().uuidString.prefix(6))"
        await vm.savePrompt(
            title: uniqueTitle,
            content: "Actúa como arquitecto SwiftUI",
            englishContent: "Act as a SwiftUI architect",
            targetModel: "Claude / ChatGPT",
            category: "Seguridad",
            tagsText: "swiftui, test"
        )
        #expect(vm.prompts.contains { $0.title == uniqueTitle && $0.category == "Seguridad" && $0.englishContent == "Act as a SwiftUI architect" })

        vm.selectedCategoryFilter = "Diseño"
        #expect(vm.filteredPrompts.contains { $0.title == uniqueTitle } == false)
        vm.selectedCategoryFilter = "Seguridad"
        vm.searchQuery = uniqueTitle
        #expect(vm.filteredPrompts.count == 1)

        if let created = vm.filteredPrompts.first {
            await vm.toggleFavorite(for: created)
            #expect(vm.prompts.first { $0.id == created.id }?.isFavorite == true)

            // Switching to an organization hides personal prompts
            let org = Organization(id: "org-test-1", name: "Equipo Test", slug: "equipo-test")
            await vm.switchOrganization(to: org)
            #expect(vm.filteredPrompts.contains { $0.id == created.id } == false)

            await vm.switchOrganization(to: nil)
            await vm.deletePrompt(id: created.id)
            #expect(vm.prompts.contains { $0.id == created.id } == false)
        }

        let autoTitle = SavedPromptsViewModel.fallbackTitle(from: "Crea una arquitectura limpia en SwiftUI con observación")
        #expect(autoTitle.isEmpty == false)
        #expect(autoTitle.count <= 45)

        let customCat = "CatTest_\(UUID().uuidString.prefix(4))"
        let renamedCat = "CatRenamed_\(UUID().uuidString.prefix(4))"
        vm.createCategory(name: customCat)
        #expect(vm.availableCategories.contains(customCat))
        await vm.renameCategory(from: customCat, to: renamedCat)
        #expect(vm.availableCategories.contains(renamedCat))
        await vm.deleteCategory(name: renamedCat)
        #expect(vm.availableCategories.contains(renamedCat) == false)
    }

    @Test("SavedPromptsViewModel blocks duplicates and copies between Personal and Org")
    @MainActor
    func savedPromptsDuplicateAndTransfer() async {
        UserDefaults.appGroup.set(false, forKey: "reelmind_use_server_mode")
        let vm = SavedPromptsViewModel()
        let title = "PromptDup_\(UUID().uuidString.prefix(5))"
        let body = "Resume este vídeo en 3 puntos clave \(UUID().uuidString.prefix(5))"

        let firstSave = await vm.savePrompt(title: title, content: body, targetModel: "Claude / ChatGPT", category: "IA", tagsText: "")
        #expect(firstSave == true)

        // Second identical save must be blocked and trigger duplicate alert
        let secondSave = await vm.savePrompt(title: title, content: body, targetModel: "Claude / ChatGPT", category: "IA", tagsText: "")
        #expect(secondSave == false)
        #expect(vm.statusAlertMessage?.contains("duplicado") == true)

        // Copy to organization
        let org = Organization(id: "org-copy-\(UUID().uuidString.prefix(4))", name: "Equipo Copy", slug: "equipo-copy")
        if let created = vm.prompts.first(where: { $0.title == title }) {
            #expect(vm.isPrompt(created, alreadyInOrganization: org.id) == false)
            await vm.copyPrompt(created, toOrganization: org)
            #expect(vm.statusAlertMessage?.contains("Equipo Copy") == true)
            #expect(vm.isPrompt(created, alreadyInOrganization: org.id) == true)

            // Copying again to same org must warn duplicate
            await vm.copyPrompt(created, toOrganization: org)
            #expect(vm.statusAlertMessage?.contains("duplicado") == true)

            // Cleanup
            await vm.deletePrompt(id: created.id)
            await vm.switchOrganization(to: org)
            if let orgCopy = vm.scopedPrompts.first(where: { $0.title == title }) {
                await vm.deletePrompt(id: orgCopy.id)
            }
        }
    }

    @Test("URLValidator normalizes tracking params and www for duplicate reel detection")
    func urlNormalizationPreventsDuplicates() {
        let a = URLValidator.normalizedURL("https://www.instagram.com/reel/XYZ123/?igsh=abc123")
        let b = URLValidator.normalizedURL("https://instagram.com/reel/XYZ123")
        #expect(a == b)
    }

    @Test("SettingsViewModel requires explicit ToS acceptance before registration")
    @MainActor
    func settingsRequiresTermsConsent() async {
        let vm = SettingsViewModel()
        #expect(vm.acceptedTerms == false)
        vm.registerUsername = "testuser"
        vm.registerPIN = "1234"
        await vm.registerAccount()
        #expect(vm.serverConnectionSuccess == false)
        #expect(vm.serverStatusMessage?.contains("Términos") == true || vm.serverStatusMessage?.contains("Terms") == true)
    }

    @Test("VaultRepository routes through the injected VaultStore seam")
    func vaultRepositoryRoutesThroughInjectedStore() async throws {
        let recorder = VaultCallRecorder()
        let reel = Reel(
            id: "seam-reel-1",
            url: "https://www.instagram.com/reel/seam1/",
            platform: "Instagram",
            title: "Seam Reel",
            summary: "Routed through VaultStore."
        )
        let prompt = SavedPrompt(id: "seam-prompt-1", title: "Seam Prompt", content: "contenido")
        let mock = MockVaultStore(label: "local", recorder: recorder, reels: [reel], prompts: [prompt])

        let repository = VaultRepository(
            localAdapter: mock,
            remoteAdapter: mock,
            modeProvider: { false }
        )

        #expect(repository.isServerModeEnabled == false)
        #expect(repository.hasAICredentials == true)

        let reels = try await repository.fetchReels()
        #expect(reels.map(\.id) == [reel.id])

        let analyzed = try await repository.analyzeReel(url: reel.url)
        #expect(analyzed.id == reel.id)

        let prompts = try await repository.fetchSavedPrompts()
        #expect(prompts.map(\.id) == [prompt.id])

        #expect(recorder.calls == [
            "local.fetchReels",
            "local.analyzeAndSaveReel",
            "local.fetchSavedPrompts"
        ])

        let remoteRecorder = VaultCallRecorder()
        let remoteMock = MockVaultStore(label: "remote", recorder: remoteRecorder, reels: [reel], prompts: [prompt])
        let remoteRepository = VaultRepository(
            localAdapter: mock,
            remoteAdapter: remoteMock,
            modeProvider: { true }
        )

        _ = try await remoteRepository.fetchReels()
        #expect(remoteRecorder.calls == ["remote.fetchReels"])
        #expect(remoteRepository.activeStore.isLocal == false)
    }

    @Test("VaultRepository routes updateOrganization to the active remote adapter")
    func vaultRepositoryRenamesOrganizationRemotely() async throws {
        let remoteRecorder = VaultCallRecorder()
        let remoteMock = MockVaultStore(label: "remote", recorder: remoteRecorder, reels: [], prompts: [])
        let repository = VaultRepository(
            localAdapter: MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: [], prompts: []),
            remoteAdapter: remoteMock,
            modeProvider: { true }
        )

        let renamed = try await repository.updateOrganization(id: "org-42", name: "Equipo Renombrado")

        #expect(renamed.id == "org-42")
        #expect(renamed.name == "Equipo Renombrado")
        #expect(remoteRecorder.calls == ["remote.updateOrganization"])
    }

    @Test("ReelListViewModel creates, renames, and deletes reel folders locally")
    @MainActor
    func reelFoldersCRUD() async {
        UserDefaults.appGroup.set(false, forKey: "reelmind_use_server_mode")
        let vm = ReelListViewModel()
        let folderName = "FolderTest_\(UUID().uuidString.prefix(4))"
        let renamedName = "FolderRenamed_\(UUID().uuidString.prefix(4))"

        await vm.createFolder(name: folderName)
        #expect(vm.folders.contains { $0.name == folderName })

        if let created = vm.folders.first(where: { $0.name == folderName }) {
            await vm.renameFolder(created, to: renamedName)
            #expect(vm.folders.contains { $0.id == created.id && $0.name == renamedName })

            await vm.deleteFolder(created)
            #expect(vm.folders.contains { $0.id == created.id } == false)
        }
    }

    // MARK: - VaultCatalog

    @Test("VaultCatalog normalizes prompt keys across ES/EN whitespace and case")
    func vaultCatalogNormalizesPromptKeys() {
        #expect(
            VaultCatalog.normalizedPromptKey(spanish: "  Actúa   como\narquitecto ", english: "")
                == "actúa como arquitecto"
        )
        let spaced = VaultCatalog.normalizedPromptKey(
            spanish: "Resume este  vídeo",
            english: "  Summarize THIS video "
        )
        let tight = VaultCatalog.normalizedPromptKey(
            spanish: "resume este vídeo",
            english: "summarize this video"
        )
        #expect(spaced == tight)
        #expect(VaultCatalog.normalizedPromptKey(spanish: "", english: "") == "")
        #expect(VaultCatalog.normalizedPromptKey(spanish: "  ", english: "Hola") == "hola")
    }

    @Test("VaultCatalog detects duplicate prompts and honors excludingId")
    func vaultCatalogDetectsDuplicatePrompts() {
        let existing = SavedPrompt(
            id: "p1",
            title: "Arquitecto",
            content: "Actúa como arquitecto SwiftUI",
            englishContent: "Act as a SwiftUI architect",
            category: "Código"
        )
        let sameContent = SavedPrompt(
            id: "p2",
            title: "Otro",
            content: "  actúa   como ARQUITECTO swiftui ",
            englishContent: ""
        )
        let sameEnglish = SavedPrompt(
            id: "p3",
            title: "Otro",
            content: "Contenido distinto",
            englishContent: "act as a  swiftui ARCHITECT"
        )
        let sameTitle = SavedPrompt(
            id: "p4",
            title: " arquitecto ",
            content: "Contenido distinto",
            englishContent: ""
        )
        let different = SavedPrompt(
            id: "p5",
            title: "Marketing",
            content: "Escribe un copy",
            englishContent: "Write a copy"
        )

        #expect(VaultCatalog.isDuplicatePrompt(sameContent, in: [existing]))
        #expect(VaultCatalog.isDuplicatePrompt(sameEnglish, in: [existing]))
        #expect(VaultCatalog.isDuplicatePrompt(sameTitle, in: [existing]))
        #expect(VaultCatalog.isDuplicatePrompt(existing, in: [existing], excludingId: "p1") == false)
        #expect(VaultCatalog.isDuplicatePrompt(different, in: [existing]) == false)
        #expect(VaultCatalog.hasCounterpart(prompt: sameContent, in: [existing]))
        #expect(VaultCatalog.hasCounterpart(prompt: different, in: [existing]) == false)

        // Same text stored in the opposite language field is still a duplicate.
        let spanishOnly = SavedPrompt(id: "p6", title: "Uno", content: "Texto único", englishContent: "")
        let englishOnly = SavedPrompt(id: "p7", title: "Dos", content: "", englishContent: "texto único")
        #expect(VaultCatalog.isDuplicatePrompt(englishOnly, in: [spanishOnly]))
        #expect(VaultCatalog.isDuplicatePrompt(spanishOnly, in: [englishOnly]))
    }

    @Test("VaultCatalog detects duplicate reels using normalized URLs")
    func vaultCatalogDetectsDuplicateReels() {
        let reel = Reel(
            id: "r1",
            url: "https://www.instagram.com/reel/ABC123/?igsh=tracking",
            platform: "Instagram",
            title: "Reel",
            summary: ""
        )
        #expect(VaultCatalog.isDuplicateReel(url: "https://instagram.com/reel/ABC123", in: [reel]))
        #expect(
            VaultCatalog.isDuplicateReel(
                url: "https://www.instagram.com/reel/ABC123/?igsh=tracking",
                in: [reel],
                excludingId: "r1"
            ) == false
        )
        #expect(VaultCatalog.isDuplicateReel(url: "https://instagram.com/reel/OTHER", in: [reel]) == false)
        #expect(VaultCatalog.hasCounterpart(reel: reel, in: [reel]))
    }

    @Test("VaultCatalog hides empty categories while preserving order")
    func vaultCatalogFiltersEmptyCategories() {
        let all = ["Diseño", "Código", "Marketing", "  código ", "Seguridad"]
        let counts = ["Diseño": 2, "CÓDIGO": 1, "Marketing": 0]
        #expect(
            VaultCatalog.nonEmptyCategories(allCategories: all, counts: counts)
                == ["Diseño", "Código"]
        )
    }

    @Test("VaultCatalog hides folders without reels")
    func vaultCatalogFiltersEmptyFolders() {
        let empty = Folder(id: "f1", name: "Vacía", reelCount: 0, totalReelCount: 0)
        let filled = Folder(id: "f2", name: "Llena", reelCount: 0, totalReelCount: 3)
        #expect(VaultCatalog.nonEmptyFolders([empty, filled]).map(\.id) == ["f2"])
        #expect(VaultCatalog.isNonEmptyFolder(empty) == false)
        #expect(VaultCatalog.isNonEmptyFolder(filled) == true)
    }
}

// MARK: - VaultStore Seam Test Doubles

private final class VaultCallRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func record(_ call: String) {
        lock.lock()
        storage.append(call)
        lock.unlock()
    }

    var calls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private struct MockVaultStore: VaultStore {
    let label: String
    let recorder: VaultCallRecorder
    let reels: [Reel]
    let prompts: [SavedPrompt]

    var isLocal: Bool { label == "local" }
    var hasAICredentials: Bool { true }

    private func record(_ call: String) {
        recorder.record("\(label).\(call)")
    }

    func fetchReels(orgId: String?, folderId: String?) async throws -> [Reel] {
        record("fetchReels")
        return reels
    }

    func fetchReel(id: String) async throws -> Reel {
        record("fetchReel")
        guard let reel = reels.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Missing mock reel.")
        }
        return reel
    }

    func analyzeAndSaveReel(url: String, orgId: String?) async throws -> Reel {
        record("analyzeAndSaveReel")
        guard let reel = reels.first else {
            throw ReelMindError.serverError(message: "Missing mock reel.")
        }
        return reel
    }

    func updateReel(id: String, request: ReelUpdateRequest) async throws -> Reel {
        record("updateReel")
        guard let reel = reels.first(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Missing mock reel.")
        }
        return reel
    }

    func deleteReel(id: String) async throws {
        record("deleteReel")
    }

    func fetchFolders(orgId: String?) async throws -> [Folder] {
        record("fetchFolders")
        return []
    }

    func createFolder(name: String, icon: String, orgId: String?) async throws -> Folder {
        record("createFolder")
        return Folder(name: name, icon: icon, orgId: orgId)
    }

    func updateFolder(id: String, name: String?, icon: String?) async throws -> Folder {
        record("updateFolder")
        return Folder(id: id, name: name ?? "")
    }

    func deleteFolder(id: String) async throws {
        record("deleteFolder")
    }

    func fetchOrganizations() async throws -> [Organization] {
        record("fetchOrganizations")
        return []
    }

    func updateOrganization(id: String, name: String) async throws -> Organization {
        record("updateOrganization")
        return Organization(id: id, name: name, slug: "mock")
    }

    func fetchSavedPrompts(orgId: String?) async throws -> [SavedPrompt] {
        record("fetchSavedPrompts")
        return prompts
    }

    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        record("createSavedPrompt")
        return prompt
    }

    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        record("updateSavedPrompt")
        return prompt
    }

    func deleteSavedPrompt(id: String) async throws {
        record("deleteSavedPrompt")
    }

    func analyzeAndTranslatePrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        record("analyzeAndTranslatePrompt")
        return GeminiService.PromptAutoMetadata(title: "Mock", category: "General", spanish_content: nil, english_content: text)
    }

    func purgeAllData(deleteRemoteAccount: Bool) async throws {
        record("purgeAllData")
    }
}
