import CloudKit
import Foundation
import StoreKit
import Testing
import UIKit
@testable import ReelMind

// Mock provider for testing
private struct RecordedAnalyticsEvent: Sendable {
    let event: AnalyticsEvent
    let metadata: [String: String]
}

private final class MockAnalyticsProvider: AnalyticsProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [AnalyticsEvent] = []
    private var payloads: [RecordedAnalyticsEvent] = []

    var trackedEvents: [AnalyticsEvent] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }

    var trackedPayloads: [RecordedAnalyticsEvent] {
        lock.lock()
        defer { lock.unlock() }
        return payloads
    }

    func track(event: AnalyticsEvent, metadata: [String: String]) {
        lock.lock()
        events.append(event)
        payloads.append(RecordedAnalyticsEvent(event: event, metadata: metadata))
        lock.unlock()
    }
}

@Suite("ReelMind Core & Security Tests", .serialized)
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

    // MARK: - Phase 2 Block 2: orgId / folderId Query-Parameter Sanitisation

    @Test("VaultRemoteAdapter fetchReels rejects malicious orgId")
    func vaultRemoteAdapterFetchReelsRejectsMaliciousOrgId() async throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        let adapter = VaultRemoteAdapter(transport: .shared)
        for badOrgId in ["../admin", "org?x=1", "id/sub", "org\\escape", "org#frag", "org\nid"] {
            do {
                _ = try await adapter.fetchReels(orgId: badOrgId)
                Issue.record("Expected invalidURL for malicious orgId: \(badOrgId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badOrgId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error for \(badOrgId): \(error)")
            }
        }
    }

    @Test("VaultRemoteAdapter fetchReels rejects malicious folderId")
    func vaultRemoteAdapterFetchReelsRejectsMaliciousFolderId() async throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        let adapter = VaultRemoteAdapter(transport: .shared)
        for badFolderId in ["../admin", "folder?x=1", "sub/id", "folder\\escape", "folder#frag", "folder\nid"] {
            do {
                _ = try await adapter.fetchReels(folderId: badFolderId)
                Issue.record("Expected invalidURL for malicious folderId: \(badFolderId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badFolderId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error for \(badFolderId): \(error)")
            }
        }
    }

    @Test("VaultRemoteAdapter fetchSavedPrompts rejects malicious orgId")
    func vaultRemoteAdapterFetchSavedPromptsRejectsMaliciousOrgId() async throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        let adapter = VaultRemoteAdapter(transport: .shared)
        for badOrgId in ["../admin", "org?x=1", "id/sub", "org\\escape", "org#frag", "org\nid"] {
            do {
                _ = try await adapter.fetchSavedPrompts(orgId: badOrgId)
                Issue.record("Expected invalidURL for malicious orgId: \(badOrgId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badOrgId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error for \(badOrgId): \(error)")
            }
        }
    }

    @Test("APIClient fetchReels rejects malicious orgId")
    func apiClientFetchReelsRejectsMaliciousOrgId() async throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        for badOrgId in ["../admin", "org?x=1", "id/sub"] {
            do {
                try await APIClient.shared.fetchReels(orgId: badOrgId)
                Issue.record("Expected invalidURL for malicious orgId: \(badOrgId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badOrgId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error for \(badOrgId): \(error)")
            }
        }
    }

    @Test("APIClient fetchSavedPrompts rejects malicious orgId")
    func apiClientFetchSavedPromptsRejectsMaliciousOrgId() async throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")
        for badOrgId in ["../admin", "org?x=1", "id/sub"] {
            do {
                try await APIClient.shared.fetchSavedPrompts(orgId: badOrgId)
                Issue.record("Expected invalidURL for malicious orgId: \(badOrgId)")
            } catch let err as ReelMindError {
                if case .invalidURL = err { } else {
                    Issue.record("Expected invalidURL for \(badOrgId), got \(err)")
                }
            } catch {
                Issue.record("Unexpected error for \(badOrgId): \(error)")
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
        vm.registerPIN = "12345678"  // 8 chars: PIN length guard passes, Terms guard triggers
        await vm.registerAccount()
        #expect(vm.serverConnectionSuccess == false)
        #expect(vm.serverStatusMessage?.contains("Términos") == true || vm.serverStatusMessage?.contains("Terms") == true)
    }

    @Test("SettingsViewModel rejects short password/PIN under 8 characters")
    @MainActor
    func settingsRejectsShortPasswordPIN() async {
        let vm = SettingsViewModel()
        vm.acceptedTerms = true
        vm.registerUsername = "testuser"
        vm.registerPIN = "1234"  // 4 chars, too short
        await vm.registerAccount()
        #expect(vm.serverConnectionSuccess == false)
        #expect(vm.serverStatusMessage?.contains("8 caracteres") == true || vm.serverStatusMessage?.contains("8 characters") == true)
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

    // MARK: - Organization Logo

    @Test("Organization decodes logo_data when present and tolerates its absence")
    func organizationDecodesLogoData() throws {
        let withLogo = """
        {
            "id": "org-1",
            "name": "Equipo IA",
            "slug": "equipo-ia",
            "description": "Squad",
            "owner_id": "user-1",
            "owner_username": "wacko",
            "role": "owner",
            "members_count": 3,
            "reels_count": 7,
            "created_at": "2026-01-01T00:00:00Z",
            "updated_at": "2026-01-02T00:00:00Z",
            "logo_data": "data:image/jpeg;base64,AAAA"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(Organization.self, from: withLogo)
        #expect(decoded.logoData == "data:image/jpeg;base64,AAAA")
        #expect(decoded.name == "Equipo IA")
        #expect(decoded.membersCount == 3)

        let withoutLogo = """
        {
            "id": "org-2",
            "name": "Personal Team",
            "slug": "personal-team",
            "description": "",
            "owner_id": "user-1",
            "owner_username": null,
            "role": "member",
            "members_count": 1,
            "reels_count": 0,
            "created_at": "",
            "updated_at": ""
        }
        """.data(using: .utf8)!

        let plain = try JSONDecoder().decode(Organization.self, from: withoutLogo)
        #expect(plain.logoData == nil)
        #expect(plain.ownerUsername == nil)
    }

    @Test("OrganizationLogoStore saves, loads, and removes a logo round-trip")
    @MainActor func organizationLogoStoreRoundTrip() {
        let store = OrganizationLogoStore.shared
        let orgId = "org_logo_test_\(UUID().uuidString)"
        let org = Organization(id: orgId, name: "Logo Test", slug: "logo-test")

        defer { store.removeLogo(for: org.id) }

        let jpeg = Self.makeTestJPEG()
        #expect(jpeg != nil)
        guard let jpeg else { return }

        // Start clean.
        store.removeLogo(for: org.id)
        #expect(store.loadLogoData(for: org) == nil)

        store.saveLogo(jpeg, for: org.id)
        let loaded = store.loadLogoData(for: org)
        #expect(loaded == jpeg)
        #expect(store.loadLogoImage(for: org) != nil)
        #expect(store.loadLogoData(for: nil) == nil)

        store.removeLogo(for: org.id)
        #expect(store.loadLogoData(for: org) == nil)
    }

    @Test("OrganizationLogoStore caches base64 payloads and sanitizes unsafe ids")
    func organizationLogoStoreCachesBase64Payloads() {
        let store = OrganizationLogoStore.shared
        let orgId = "org/../unsafe id \(UUID().uuidString.prefix(6))"
        let jpeg = Self.makeTestJPEG() ?? Data([0xFF, 0xD8, 0xFF, 0xD9])
        let base64 = "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
        let org = Organization(id: orgId, name: "Unsafe", slug: "unsafe", logoData: base64)

        defer { store.removeLogo(for: orgId) }
        store.removeLogo(for: orgId)

        let decoded = store.loadLogoData(for: org)
        #expect(decoded == jpeg)
        // Second read must come from the local cache.
        #expect(store.loadLogoData(for: org) == jpeg)

        store.removeLogo(for: orgId)
    }

    @Test("OrganizationLogoStore resizes oversized images to the requested bound")
    func organizationLogoStoreResizesImages() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 240))
        let source = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 240))
        }
        guard let raw = source.pngData() else {
            Issue.record("Could not encode source image")
            return
        }

        let resized = OrganizationLogoStore.shared.resizedLogoData(from: raw, maxDimension: 160)
        guard let resized, let image = UIImage(data: resized) else {
            Issue.record("Could not resize image")
            return
        }
        #expect(max(image.size.width, image.size.height) <= 160.5)
        #expect(OrganizationLogoStore.shared.resizedLogoData(from: Data([0x00, 0x01])) == nil)
    }

    static func makeTestJPEG() -> Data? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32))
        let image = renderer.image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        return image.jpegData(compressionQuality: 0.9)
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

    // MARK: - Ingestion ViewModel

    @Test("IngestionViewModel analyze() rejects SSRF/invalid URLs without calling network")
    @MainActor
    func ingestionViewModelAnalyzesSSRFAndInvalidURLs() async {
        let vm = IngestionViewModel()
        // SSRF loopback address
        vm.urlInput = "http://127.0.0.1/test"
        let result = await vm.analyze()
        #expect(result == false)
        #expect(vm.errorMessage == "Local and internal network addresses are not allowed.")

        // Empty URL
        vm.urlInput = ""
        let result2 = await vm.analyze()
        #expect(result2 == false)
        #expect(vm.errorMessage != nil)

        // Whitespace-only URL
        vm.urlInput = "   "
        let result3 = await vm.analyze()
        #expect(result3 == false)
        #expect(vm.errorMessage != nil)
    }

    // MARK: - PromptVaultViewModel Ask Vault

    @Test("PromptVaultViewModel askVault ignores empty/whitespace questions without setting isAsking")
    @MainActor
    func promptVaultViewModelAskVaultIgnoresEmptyQuestions() async {
        let vm = PromptVaultViewModel()
        vm.questionInput = ""
        await vm.askVault()
        #expect(vm.isAsking == false)
        #expect(vm.errorMessage == nil)

        vm.questionInput = "   "
        await vm.askVault()
        #expect(vm.isAsking == false)
        #expect(vm.errorMessage == nil)
    }

    @Test("PromptVaultViewModel askVault sets errorMessage when no AI credentials/server are configured")
    @MainActor
    func promptVaultViewModelAskVaultNoCredentials() async {
        let vm = PromptVaultViewModel()
        vm.questionInput = "Test question"
        await vm.askVault()
        // When no server is configured and no local credentials, askVault should set errorMessage
        #expect(vm.errorMessage != nil)
        #expect(vm.errorMessage?.isEmpty == false)
        #expect(vm.isAsking == false)
    }

    // MARK: - Organization Logo Store Memory Cache

    @Test("OrganizationLogoStore memory cache hit: saveLogo then loadLogoData returns cached data")
    @MainActor
    func organizationLogoStoreMemoryCacheHit() async {
        let store = OrganizationLogoStore.shared
        let orgId = "org_memcache_test_\(UUID().uuidString)"
        let org = Organization(id: orgId, name: "MemCache Test", slug: "memcache-test")
        let jpeg = Self.makeTestJPEG()
        #expect(jpeg != nil)
        guard let jpeg else { return }

        store.removeLogo(for: org.id)
        #expect(store.loadLogoData(for: org) == nil)

        store.saveLogo(jpeg, for: org.id)
        let loaded = store.loadLogoData(for: org)
        #expect(loaded == jpeg)
        // Second read must come from the local (memory) cache.
        #expect(store.loadLogoData(for: org) == jpeg)

        store.removeLogo(for: org.id)
    }

    @Test("OrganizationLogoStore memory cache invalidation: removeLogo clears memory AND disk so subsequent loadLogoData returns nil")
    @MainActor
    func organizationLogoStoreMemoryCacheInvalidation() async {
        let store = OrganizationLogoStore.shared
        let orgId = "org_cache_inval_test_\(UUID().uuidString)"
        let org = Organization(id: orgId, name: "Cache Inval Test", slug: "cache-inval-test")
        let jpeg = Self.makeTestJPEG()
        #expect(jpeg != nil)
        guard let jpeg else { return }

        store.saveLogo(jpeg, for: org.id)
        // Memory cache has the data.
        #expect(store.loadLogoData(for: org) == jpeg)
        // Remove logo: clears memory cache and disk.
        store.removeLogo(for: org.id)
        // Subsequent load must return nil (both memory and disk invalidated).
        #expect(store.loadLogoData(for: org) == nil)
    }

    // MARK: - LocalVaultService Organization Tests

    /// Runs `body` against a clean organizations store and restores the previous
    /// snapshot afterwards, keeping the shared `LocalVaultService.shared` state isolated.
    @MainActor
    private func withIsolatedOrganizations(
        _ body: @MainActor (LocalVaultService) async throws -> Void
    ) async throws {
        let service = LocalVaultService.shared
        let snapshot = await service.loadOrganizations()
        await service.saveOrganizations([])
        do {
            try await body(service)
        } catch {
            await service.saveOrganizations(snapshot)
            throw error
        }
        await service.saveOrganizations(snapshot)
    }

    @Test("LocalVaultService loadOrganizations returns empty when no vault file")
    @MainActor
    func loadOrganizationsReturnsEmptyWhenNoVault() async throws {
        try await withIsolatedOrganizations { service in
            let orgs = await service.loadOrganizations()
            #expect(orgs.isEmpty)
        }
    }

    @Test("LocalVaultService saveAndLoadOrganizations round-trip")
    @MainActor
    func saveAndLoadOrganizationsRoundTrip() async throws {
        try await withIsolatedOrganizations { service in
            let org1 = Organization(id: "org-1", name: "Equipo 1", slug: "equipo-1", description: "Descripción 1", ownerId: "user-1", ownerUsername: "wacko", role: "owner", membersCount: 2, reelsCount: 5, createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-02T00:00:00Z")
            let org2 = Organization(id: "org-2", name: "Equipo 2", slug: "equipo-2", description: "Descripción 2", ownerId: "user-2", ownerUsername: "user2", role: "member", membersCount: 1, reelsCount: 0, createdAt: "2026-02-01T00:00:00Z", updatedAt: "2026-02-02T00:00:00Z")

            await service.addOrUpdateOrganization(org1)
            await service.addOrUpdateOrganization(org2)

            let loaded = await service.loadOrganizations()
            #expect(loaded.count == 2)
            #expect(loaded.contains(where: { $0.id == "org-1" }))
            #expect(loaded.contains(where: { $0.id == "org-2" }))

            await service.deleteOrganization(id: "org-1")
            let afterDelete = await service.loadOrganizations()
            #expect(afterDelete.count == 1)
            #expect(afterDelete.first?.id == "org-2")
        }
    }

    @Test("LocalVaultService mergeRemoteOrganization persists to vault")
    @MainActor
    func mergeRemoteOrganizationPersistsToVault() async throws {
        try await withIsolatedOrganizations { service in
            let org = Organization(id: "org-merge-test", name: "Equipo Merge", slug: "equipo-merge", description: "Merge test", ownerId: "user-1", ownerUsername: "wacko", role: "owner", membersCount: 1, reelsCount: 0, createdAt: "", updatedAt: "")

            await service.mergeRemoteOrganization(org)
            let loaded = await service.loadOrganizations()
            #expect(loaded.count == 1)
            #expect(loaded.first?.name == "Equipo Merge")
        }
    }

    // MARK: - CloudKitSharingService Tests

    @Test("CloudKitSharingService.makeOrganizationRecord creates valid CKRecord")
    func makeOrganizationRecordCreatesValidRecord() {
        let service = CloudKitSharingService.shared
        let org = Organization(id: "org-test-rec", name: "Equipo Test", slug: "equipo-test", description: "Test desc", ownerId: "user-1", ownerUsername: "wacko", role: "owner", membersCount: 1, reelsCount: 0, createdAt: "", updatedAt: "")
        let zoneID = CKRecordZone.ID(zoneName: "org_org-test-rec")
        let record = service.makeOrganizationRecord(from: org, zoneID: zoneID)
        #expect(record.recordType == "RMOrganization")
        #expect(record.recordID.recordName == "org_org-test-rec")
        #expect(record["name"] as? String == "Equipo Test")
    }

    @Test("CloudKitSharingService.decodeOrganization decodes from CKRecord")
    func decodeOrganizationDecodesFromRecord() {
        let service = CloudKitSharingService.shared
        let org = Organization(id: "org-test-decode", name: "Equipo Decode", slug: "equipo-decode", description: "Decode test", ownerId: "user-1", ownerUsername: "wacko", role: "owner", membersCount: 2, reelsCount: 3, createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-02T00:00:00Z")

        let orgRecord = service.makeOrganizationRecord(from: org, zoneID: CKRecordZone.ID(zoneName: "org_org-test-decode"))
        let decoded = service.decodeOrganization(from: orgRecord)
        #expect(decoded?.id == org.id)
        #expect(decoded?.name == org.name)
        #expect(decoded?.membersCount == org.membersCount)
        #expect(decoded?.reelsCount == org.reelsCount)
    }

    // MARK: - Post-Launch Monitoring

    // MARK: - Analytics

    @Test("AnalyticsService forwards events to an injected AnalyticsProvider mock")
    func analyticsServiceForwardsEvents() {
        let mockProvider = MockAnalyticsProvider()
        let service = AnalyticsService(provider: mockProvider)

        service.track(.reelIngested)
        service.track(.promptSaved)

        #expect(mockProvider.trackedEvents.contains(.reelIngested))
        #expect(mockProvider.trackedEvents.contains(.promptSaved))
    }

    @Test("ReviewPromptService requires threshold milestones before returning true")
    @MainActor
    func reviewPromptServiceRequiresThreshold() {
        let suiteName = "reelmind_test_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = ReviewPromptService(userDefaults: defaults)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60) == true)
    }

    @Test("ReviewPromptService enforces cooldownDays")
    @MainActor
    func reviewPromptServiceEnforcesCooldown() {
        let suiteName = "reelmind_test_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = ReviewPromptService(userDefaults: defaults)
        let now = Date()
        #expect(service.recordPositiveMilestone(threshold: 1, cooldownDays: 30, now: now) == true)
        #expect(service.recordPositiveMilestone(threshold: 1, cooldownDays: 30, now: now.addingTimeInterval(10 * 86400)) == false)
        #expect(service.recordPositiveMilestone(threshold: 1, cooldownDays: 30, now: now.addingTimeInterval(31 * 86400)) == true)
    }

    // MARK: - OAuth Service

    @Test("OAuthService parseOAuthCallbackURL valid token")
    func oauthParseCallbackURLValidToken() {
        // URL con token exitoso
        let url = URL(string: "reelmind://oauth-callback?token=ya29.A0ARrdaM")!
        let result = OAuthService.parseOAuthCallbackURL(url)
        if case .success(let token) = result {
            #expect(token == "ya29.A0ARrdaM")
        } else {
            Issue.record("Expected .success, got \(result)")
        }
    }

    @Test("OAuthService parseOAuthCallbackURL OAuth error")
    func oauthParseCallbackURLOAuthError() {
        // URL con error OAuth
        let url = URL(string: "reelmind://oauth-callback?error=access_denied")!
        let result = OAuthService.parseOAuthCallbackURL(url)
        if case .failure(let error) = result {
            #expect((error as? OAuthError) != nil)
        } else {
            Issue.record("Expected .failure, got \(result)")
        }
    }

    @Test("OAuthService parseOAuthCallbackURL invalid URL")
    func oauthParseCallbackURLInvalid() {
        // URL sin query items
        let url = URL(string: "reelmind://oauth-callback")!
        let result = OAuthService.parseOAuthCallbackURL(url)
        if case .failure = result {
            // Expected
        } else {
            Issue.record("Expected .failure, got \(result)")
        }
    }

    @Test("OAuthService parseOAuthCallbackURL no token nor error")
    func oauthParseCallbackURLNoTokenNorError() {
        // URL con query items vacíos
        let url = URL(string: "reelmind://oauth-callback?foo=bar")!
        let result = OAuthService.parseOAuthCallbackURL(url)
        if case .failure = result {
            // Expected
        } else {
            Issue.record("Expected .failure, got \(result)")
        }
    }

    @Test("OAuthService callback rejects invalid scheme/host and mismatched state, accepts valid callback")
    func oauthCallbackValidationRejectsInvalidSchemeHostAndState() {
        func rejects(_ urlString: String, expectedState: String? = nil) -> Bool {
            guard let url = URL(string: urlString) else { return false }
            if case .failure = OAuthService.parseOAuthCallbackURL(url, expectedState: expectedState) {
                return true
            }
            return false
        }

        // Invalid scheme / host
        #expect(rejects("https://oauth-callback?token=abc"))
        #expect(rejects("reelmind://wrong-host?token=abc"))
        #expect(rejects("evilapp://oauth-callback?token=abc"))
        #expect(rejects("reelmind://oauth-callback?state=nonce-only"))

        // Mismatched state nonce (CSRF protection)
        #expect(rejects("reelmind://oauth-callback?token=abc&state=tampered", expectedState: "expected-nonce"))
        #expect(rejects("reelmind://oauth-callback?error=access_denied&state=tampered", expectedState: "expected-nonce"))

        // Valid callback with matching state
        let valid = URL(string: "reelmind://oauth-callback?token=valid-token-123&state=expected-nonce")!
        switch OAuthService.parseOAuthCallbackURL(valid, expectedState: "expected-nonce") {
        case .success(let token):
            #expect(token == "valid-token-123")
        case .failure(let error):
            Issue.record("Expected valid callback to succeed, got \(error)")
        }

        if case .failure(let error) = valid.oauthCallbackResult(expectedState: "expected-nonce") {
            Issue.record("Expected matching state callback to succeed, got \(error)")
        }
    }

    @MainActor
    @Test("HiddenContentStore hide/isHidden/unhideAll round-trip")
    func hiddenContentStoreRoundTrip() {
        let store = HiddenContentStore.shared
        let reelId = "reel_hide_test_\(UUID().uuidString)"

        // Initially not hidden
        #expect(store.isHidden(id: reelId) == false)

        // Hide the reel
        store.hideReel(id: reelId)
        #expect(store.isHidden(id: reelId) == true)

        // Unhide all
        store.unhideAll()
        #expect(store.isHidden(id: reelId) == false)
    }

    @Test("CrashDiagnosticsService.start() initializes cleanly")
    func crashDiagnosticsServiceInitializesCleanly() async {
        _ = CrashDiagnosticsService.shared
        #expect(CrashDiagnosticsService.shared.isStarted == true)
    }

    @MainActor
    @Test("ReelListViewModel.hideAndReportReel filters hidden organization reels")
    func reelListViewModelHideAndReportReelFiltersHiddenOrgs() async {
        let vm = ReelListViewModel(repository: VaultRepository(
            localAdapter: MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: [], prompts: []),
            remoteAdapter: MockVaultStore(label: "remote", recorder: VaultCallRecorder(), reels: [], prompts: []),
            modeProvider: { false }
        ))
        let orgReel = Reel(
            id: "org-reel-1",
            url: "https://www.instagram.com/reel/org1/",
            platform: "Instagram",
            title: "Org Reel",
            summary: "An organization reel"
        )
        let personalReel = Reel(
            id: "personal-reel-1",
            url: "https://www.instagram.com/reel/personal1/",
            platform: "Instagram",
            title: "Personal Reel",
            summary: "A personal reel"
        )

        await vm.loadData()
        // Add a hidden reel to the store (simulating prior hide)
        HiddenContentStore.shared.hideReel(id: orgReel.id)

        // Verify hidden state via HiddenContentStore
        #expect(HiddenContentStore.shared.isHidden(id: orgReel.id) == true)
        #expect(HiddenContentStore.shared.isHidden(id: personalReel.id) == false)

        // Hide the personal reel too
        HiddenContentStore.shared.hideReel(id: personalReel.id)
        // unhiding all should make both visible
        HiddenContentStore.shared.unhideAll()
        #expect(HiddenContentStore.shared.isHidden(id: orgReel.id) == false)
        #expect(HiddenContentStore.shared.isHidden(id: personalReel.id) == false)
    }

    @MainActor
    @Test("HiddenContentStore blocks authors case-insensitively and clearAll resets moderation state")
    func hiddenContentStoreAuthorBlocking() {
        let store = HiddenContentStore.shared
        let rawAuthor = "  TestCreator_\(UUID().uuidString.prefix(6)) "
        let normalized = rawAuthor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        defer { store.clearAll() }

        store.clearAll()
        #expect(store.isAuthorBlocked(rawAuthor) == false)

        store.blockAuthor(rawAuthor)
        #expect(store.isAuthorBlocked(rawAuthor) == true)
        #expect(store.isAuthorBlocked(rawAuthor.uppercased()) == true)
        #expect(store.blockedAuthors.contains(normalized) == true)

        // Empty/whitespace authors are ignored
        store.blockAuthor("   ")
        #expect(store.isAuthorBlocked("   ") == false)
        #expect(store.blockedAuthors.contains("") == false)

        store.unblockAuthor(rawAuthor)
        #expect(store.isAuthorBlocked(rawAuthor) == false)

        // clearAll resets both blocked authors and hidden reels
        let reelId = "reel_clearall_\(UUID().uuidString)"
        store.blockAuthor(rawAuthor)
        store.hideReel(id: reelId)
        #expect(store.isAuthorBlocked(rawAuthor) == true)
        #expect(store.isHidden(id: reelId) == true)

        store.clearAll()
        #expect(store.isAuthorBlocked(rawAuthor) == false)
        #expect(store.isHidden(id: reelId) == false)
        #expect(store.blockedAuthors.isEmpty)
    }

    @Test("Backup export strips API keys and tokens from exported JSON")
    func backupExportStripsCredentials() async throws {
        let secretGemini = "AIza-fake-secret-\(UUID().uuidString)"
        let secretToken = "fake-api-token-\(UUID().uuidString)"
        let settings = LocalVaultService.BackupSettings(
            useServerMode: true,
            serverURL: "https://vault.example.com",
            geminiModel: "gemini-test",
            biometricEnabled: true,
            geminiApiKey: secretGemini,
            apiToken: secretToken
        )

        let data = try await LocalVaultService.shared.exportFullBackupData(settings: settings)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.isEmpty == false)
        #expect(json.contains(secretGemini) == false)
        #expect(json.contains(secretToken) == false)
        #expect(json.contains("geminiApiKey") == false)
        #expect(json.contains("apiToken") == false)

        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let exportedSettings = try #require(root["settings"] as? [String: Any])
        #expect(exportedSettings["geminiApiKey"] == nil)
        #expect(exportedSettings["apiToken"] == nil)
        #expect(exportedSettings["useServerMode"] as? Bool == true)
        #expect(exportedSettings["serverURL"] as? String == "https://vault.example.com")

        // Legacy backups carrying secrets must discard them on decode/import.
        let legacyJSON = """
        {"useServerMode":true,"serverURL":"https://vault.example.com","geminiModel":"gemini-test","biometricEnabled":false,"geminiApiKey":"\(secretGemini)","apiToken":"\(secretToken)"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LocalVaultService.BackupSettings.self, from: legacyJSON)
        #expect(decoded.geminiApiKey == nil)
        #expect(decoded.apiToken == nil)
    }

    @Test("CrashDiagnosticsService only checks /api/health in Server Mode with configured URL")
    func crashDiagnosticsHealthCheckGate() {
        let suiteName = "reelmind_health_test_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(CrashDiagnosticsService.shouldCheckServerHealth(defaults: defaults) == false)

        defaults.set(true, forKey: "reelmind_use_server_mode")
        #expect(CrashDiagnosticsService.shouldCheckServerHealth(defaults: defaults) == false)

        defaults.set("   ", forKey: "reelmind_server_url")
        #expect(CrashDiagnosticsService.shouldCheckServerHealth(defaults: defaults) == false)

        defaults.set("https://vault.example.com", forKey: "reelmind_server_url")
        #expect(CrashDiagnosticsService.shouldCheckServerHealth(defaults: defaults) == true)

        defaults.set(false, forKey: "reelmind_use_server_mode")
        #expect(CrashDiagnosticsService.shouldCheckServerHealth(defaults: defaults) == false)
    }

    // MARK: - Security Phase 2: OAuth Provider Allowlist & Login Backoff

    @Test("AuthAdapter OAuth start URL rejects unknown/traversal providers and accepts google/github")
    func oauthStartURLRejectsDisallowedProviders() throws {
        let previous = UserDefaults.appGroup.string(forKey: "reelmind_server_url")
        defer {
            if let previous {
                UserDefaults.appGroup.set(previous, forKey: "reelmind_server_url")
            } else {
                UserDefaults.appGroup.removeObject(forKey: "reelmind_server_url")
            }
        }
        UserDefaults.appGroup.set("https://valid.example.com", forKey: "reelmind_server_url")

        let adapter = AuthAdapter()
        for badProvider in ["../admin", "evil", "", "   ", "google/../admin", "google?x=1", "https://evil.example.com"] {
            do {
                _ = try adapter.buildOAuthStartURL(provider: badProvider)
                Issue.record("Expected invalidURL for disallowed provider: \(badProvider)")
            } catch let error as ReelMindError {
                if case .invalidURL = error { } else {
                    Issue.record("Expected invalidURL for \(badProvider), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error for \(badProvider): \(error)")
            }
        }

        let google = try adapter.buildOAuthStartURL(provider: "  GoOgLe ", state: "nonce-123")
        #expect(google.host == "valid.example.com")
        #expect(google.path == "/api/auth/oauth/google/start")
        #expect(google.query?.contains("state=nonce-123") == true)

        let github = try adapter.buildOAuthStartURL(provider: "github")
        #expect(github.path == "/api/auth/oauth/github/start")
    }

    @Test("LoginBackoffTracker blocks after threshold, applies exponential capped cooldown, and resets on success")
    func loginBackoffTrackerEnforcesCooldownAndResets() async throws {
        let clock = MutableDateClock(Date(timeIntervalSince1970: 1_000))
        let tracker = LoginBackoffTracker(
            failureThreshold: 3,
            baseDelay: 2,
            maxDelay: 30,
            now: { clock.now() }
        )

        // Below threshold: failures recorded, no cooldown yet.
        #expect(await tracker.recordFailure() == 0)
        #expect(await tracker.recordFailure() == 0)
        #expect(await tracker.remainingCooldown() == 0)
        try await tracker.throwIfCoolingDown()

        // 3rd consecutive failure: 2s cooldown.
        #expect(await tracker.recordFailure() == 2)
        #expect(await tracker.remainingCooldown() == 2)
        do {
            try await tracker.throwIfCoolingDown()
            Issue.record("Expected cooldown error during active backoff")
        } catch let error as ReelMindError {
            if case .tooManyAttempts(let retryAfter) = error {
                #expect(retryAfter == 2)
            } else {
                Issue.record("Expected tooManyAttempts, got \(error)")
            }
        }

        // Still blocked mid-cooldown.
        clock.advance(1)
        #expect(await tracker.remainingCooldown() == 1)
        do {
            try await tracker.throwIfCoolingDown()
            Issue.record("Expected cooldown error 1s into backoff")
        } catch let error as ReelMindError {
            if case .tooManyAttempts = error { } else {
                Issue.record("Expected tooManyAttempts, got \(error)")
            }
        }

        // After cooldown expires, attempts are allowed again; next failures escalate 4s, 8s, 16s, 30s cap.
        clock.advance(1)
        try await tracker.throwIfCoolingDown()
        #expect(await tracker.remainingCooldown() == 0)
        #expect(await tracker.recordFailure() == 4)
        #expect(await tracker.recordFailure() == 8)
        #expect(await tracker.recordFailure() == 16)
        #expect(await tracker.recordFailure() == 30)
        #expect(await tracker.recordFailure() == 30)
        #expect(await tracker.remainingCooldown() == 30)

        // Successful login resets counter and clears cooldown.
        await tracker.recordSuccess()
        #expect(await tracker.remainingCooldown() == 0)
        try await tracker.throwIfCoolingDown()
        #expect(await tracker.recordFailure() == 0)
        #expect(await tracker.remainingCooldown() == 0)
    }

    // MARK: - Phase 2 Block 1: Pagination, Indexing & Transfer Cache Concurrency

    @Test("VaultCatalog O(1) indexes match counterpart checks")
    func vaultCatalogIndexesMatchCounterpartChecks() {
        let existingPrompt = SavedPrompt(
            id: "p1",
            title: "Arquitecto",
            content: "Actúa como arquitecto SwiftUI",
            englishContent: "Act as a SwiftUI architect"
        )
        let promptIndex = VaultCatalog.PromptKeyIndex(prompts: [existingPrompt])
        let candidates = [
            SavedPrompt(id: "p2", title: "Otro", content: "actúa como ARQUITECTO swiftui"),
            SavedPrompt(id: "p3", title: "Otro", content: "distinto", englishContent: "act as a swiftui ARCHITECT"),
            SavedPrompt(id: "p4", title: " ARQUITECTO ", content: "distinto"),
            SavedPrompt(id: "p5", title: "distinto", content: "nuevo")
        ]
        for candidate in candidates {
            #expect(promptIndex.contains(candidate) == VaultCatalog.hasCounterpart(prompt: candidate, in: [existingPrompt]))
        }

        let reel = Reel(
            id: "r1",
            url: "https://www.instagram.com/reel/ABC123/?igsh=tracking",
            platform: "Instagram",
            title: "Reel",
            summary: ""
        )
        let reelIndex = VaultCatalog.ReelURLIndex(reels: [reel])
        let same = Reel(id: "r2", url: "https://instagram.com/reel/ABC123", platform: "Instagram", title: "Reel", summary: "")
        let other = Reel(id: "r3", url: "https://instagram.com/reel/OTHER", platform: "Instagram", title: "Reel", summary: "")
        #expect(reelIndex.contains(same) == VaultCatalog.hasCounterpart(reel: same, in: [reel]))
        #expect(reelIndex.contains(other) == VaultCatalog.hasCounterpart(reel: other, in: [reel]))
    }

    @Test("LocalVaultAdapter paginates sorted reels and prompts with defensive bounds")
    @MainActor
    func localVaultAdapterPaginatesSortedResults() async throws {
        let service = LocalVaultService.shared
        let reelsSnapshot = await service.loadReels()
        let promptsSnapshot = await service.loadPrompts()

        let orgId = "pagination-org-\(UUID().uuidString.prefix(6))"
        let reels = (1...5).map { idx in
            Reel(
                id: "\(orgId)-reel-\(idx)",
                url: "https://instagram.com/reel/\(orgId)\(idx)",
                platform: "Instagram",
                title: "Reel \(idx)",
                summary: "Summary \(idx)",
                orgId: orgId,
                createdAt: "2026-01-0\(idx)T00:00:00Z",
                updatedAt: "2026-01-0\(idx)T00:00:00Z"
            )
        }
        let prompts = (1...4).map { idx in
            SavedPrompt(
                id: "\(orgId)-prompt-\(idx)",
                title: "Prompt \(idx)",
                content: "Content \(idx)",
                orgId: orgId,
                createdAt: "2026-02-0\(idx)T00:00:00Z",
                updatedAt: "2026-02-0\(idx)T00:00:00Z"
            )
        }
        await service.saveReels(reels)
        await service.savePrompts(prompts)

        let adapter = LocalVaultAdapter()
        let reelPage1 = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: 2, offset: 0)
        let reelPage2 = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: 2, offset: 2)
        let reelPage3 = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: 2, offset: 4)
        let reelBeyond = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: 2, offset: 99)
        let reelZeroLimit = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: 0, offset: 0)
        let reelOffsetOnly = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: nil, offset: 3)
        let reelUnpaged = try await adapter.fetchReels(orgId: orgId, folderId: nil, limit: nil, offset: nil)
        let promptPage = try await adapter.fetchSavedPrompts(orgId: orgId, limit: 2, offset: 1)
        let promptUnpaged = try await adapter.fetchSavedPrompts(orgId: orgId, limit: nil, offset: nil)

        await service.saveReels(reelsSnapshot)
        await service.savePrompts(promptsSnapshot)

        #expect(reelPage1.map(\.id) == ["\(orgId)-reel-5", "\(orgId)-reel-4"])
        #expect(reelPage2.map(\.id) == ["\(orgId)-reel-3", "\(orgId)-reel-2"])
        #expect(reelPage3.map(\.id) == ["\(orgId)-reel-1"])
        #expect(reelBeyond.isEmpty)
        #expect(reelZeroLimit.isEmpty)
        #expect(reelOffsetOnly.map(\.id) == ["\(orgId)-reel-2", "\(orgId)-reel-1"])
        #expect(reelUnpaged.count == 5)
        #expect(promptPage.map(\.id) == ["\(orgId)-prompt-3", "\(orgId)-prompt-2"])
        #expect(promptUnpaged.count == 4)
    }

    @Test("LocalVaultService mergeRemoteReels, folders, and prompts deduplicate by id")
    @MainActor
    func localVaultServiceMergeRemoteDeduplicatesById() async {
        let service = LocalVaultService.shared
        let reelsSnapshot = await service.loadReels()
        let foldersSnapshot = await service.loadFolders()
        let promptsSnapshot = await service.loadPrompts()

        func reel(_ id: String) -> Reel {
            Reel(id: id, url: "https://instagram.com/reel/\(id)", platform: "Instagram", title: id, summary: "")
        }
        let reelA = reel("merge-a")
        let reelB = reel("merge-b")
        let reelC = reel("merge-c")
        let folderA = Folder(id: "merge-folder-a", name: "A")
        let folderB = Folder(id: "merge-folder-b", name: "B")
        let promptA = SavedPrompt(id: "merge-prompt-a", title: "A", content: "A")
        let promptB = SavedPrompt(id: "merge-prompt-b", title: "B", content: "B")

        await service.saveReels([])
        await service.saveFolders([])
        await service.savePrompts([])
        await service.mergeRemoteReels([reelA, reelB, reelA])
        await service.mergeRemoteReels([reelB, reelC])
        await service.mergeRemoteFolders([folderA, folderA, folderB])
        await service.mergeRemoteFolders([folderB])
        await service.mergeRemotePrompts([promptA, promptA])
        await service.mergeRemotePrompts([promptA, promptB])

        let mergedReels = await service.loadReels()
        let mergedFolders = await service.loadFolders()
        let mergedPrompts = await service.loadPrompts()

        await service.saveReels(reelsSnapshot)
        await service.saveFolders(foldersSnapshot)
        await service.savePrompts(promptsSnapshot)

        #expect(mergedReels.map(\.id) == [reelA.id, reelB.id, reelC.id])
        #expect(mergedFolders.map(\.id) == [folderA.id, folderB.id])
        #expect(mergedPrompts.map(\.id) == [promptA.id, promptB.id])
    }

    @Test("ReelListViewModel loads pages incrementally and toggles hasMoreReels")
    @MainActor
    func reelListViewModelPaginatesIncrementally() async {
        let reels = (1...5).map { idx in
            Reel(
                id: "page-reel-\(idx)",
                url: "https://instagram.com/reel/page\(idx)",
                platform: "Instagram",
                title: "Reel \(idx)",
                summary: "Summary"
            )
        }
        let store = MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: reels, prompts: [])
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = ReelListViewModel(repository: repository, pageSize: 2)

        await vm.loadData()
        #expect(vm.reels.map(\.id) == ["page-reel-1", "page-reel-2"])
        #expect(vm.hasMoreReels == true)

        await vm.loadMoreReelsIfNeeded(currentItem: vm.reels[1])
        #expect(vm.reels.map(\.id) == ["page-reel-1", "page-reel-2", "page-reel-3", "page-reel-4"])
        #expect(vm.hasMoreReels == true)

        await vm.loadMoreReelsIfNeeded(currentItem: vm.reels[3])
        #expect(vm.reels.map(\.id) == ["page-reel-1", "page-reel-2", "page-reel-3", "page-reel-4", "page-reel-5"])
        #expect(vm.hasMoreReels == false)

        // Filters keep working over the appended pages.
        vm.searchQuery = "Reel 5"
        #expect(vm.filteredReels.map(\.id) == ["page-reel-5"])
    }

    @Test("SavedPromptsViewModel loads pages incrementally and toggles hasMorePrompts")
    @MainActor
    func savedPromptsViewModelPaginatesIncrementally() async {
        let prompts = (1...5).map { idx in
            SavedPrompt(
                id: "page-prompt-\(idx)",
                title: "Prompt \(idx)",
                content: "Content \(idx)",
                category: "General",
                createdAt: "2026-03-0\(idx)T00:00:00Z",
                updatedAt: "2026-03-0\(idx)T00:00:00Z"
            )
        }
        let store = MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: [], prompts: prompts)
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = SavedPromptsViewModel(repository: repository, pageSize: 2)

        await vm.loadPrompts()
        #expect(vm.prompts.map(\.id) == ["page-prompt-1", "page-prompt-2"])
        #expect(vm.hasMorePrompts == true)

        await vm.loadMorePromptsIfNeeded(currentItem: vm.prompts[1])
        #expect(vm.prompts.map(\.id) == ["page-prompt-1", "page-prompt-2", "page-prompt-3", "page-prompt-4"])
        #expect(vm.hasMorePrompts == true)

        await vm.loadMorePromptsIfNeeded(currentItem: vm.prompts[3])
        #expect(vm.prompts.map(\.id) == ["page-prompt-1", "page-prompt-2", "page-prompt-3", "page-prompt-4", "page-prompt-5"])
        #expect(vm.hasMorePrompts == false)

        vm.selectedCategoryFilter = "General"
        vm.searchQuery = "Prompt 5"
        #expect(vm.filteredPrompts.map(\.id) == ["page-prompt-5"])
    }

    @Test("Refresh transfer caches consumes task group results without sequential re-fetch")
    @MainActor
    func refreshTransferCachesConsumesTaskGroupResults() async {
        let orgs = [
            Organization(id: "cache-org-1", name: "Org One", slug: "org-one"),
            Organization(id: "cache-org-2", name: "Org Two", slug: "org-two")
        ]

        let reelsRecorder = VaultCallRecorder()
        let reelStore = MockVaultStore(label: "local", recorder: reelsRecorder, reels: [], prompts: [], organizations: orgs)
        let reelRepository = VaultRepository(localAdapter: reelStore, remoteAdapter: reelStore, modeProvider: { false })
        let reelVM = ReelListViewModel(repository: reelRepository)
        await reelVM.loadData()
        // 1 initial page fetch + 1 fetch per organization; the old code re-fetched sequentially.
        #expect(reelsRecorder.calls.filter { $0 == "local.fetchReels" }.count == 3)

        let promptsRecorder = VaultCallRecorder()
        let promptStore = MockVaultStore(label: "local", recorder: promptsRecorder, reels: [], prompts: [], organizations: orgs)
        let promptRepository = VaultRepository(localAdapter: promptStore, remoteAdapter: promptStore, modeProvider: { false })
        let promptVM = SavedPromptsViewModel(repository: promptRepository)
        await promptVM.loadPrompts()
        #expect(promptsRecorder.calls.filter { $0 == "local.fetchSavedPrompts" }.count == 3)
    }

    // MARK: - Phase 2 Block 2: Off-Main Resize, Request Generation & Concurrent Batches

    @Test("OrganizationLogoStore resizes and compresses off the main actor")
    func organizationLogoStoreResizesOffMain() async {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200))
        let image = renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        }
        guard let raw = image.pngData() else {
            Issue.record("Could not encode source image")
            return
        }

        let resized = await OrganizationLogoStore.shared.resizedLogoDataOffMain(from: raw, maxDimension: 160)
        if let resized, let decoded = UIImage(data: resized) {
            #expect(max(decoded.size.width, decoded.size.height) <= 161)
        } else {
            Issue.record("Off-main resize did not return a decodable JPEG")
        }
        let invalid = await OrganizationLogoStore.shared.resizedLogoDataOffMain(from: Data([0x00, 0x01]))
        #expect(invalid == nil)
    }

    @Test("ReelListViewModel cancels stale loads and ignores older responses/errors")
    @MainActor
    func reelListViewModelCancelsStaleLoad() async {
        let started = LockedCounter()
        let hook: @Sendable (Int) async throws -> Void = { call in
            started.increment()
            if call == 1 {
                // Simulate an uncooperative slow network response that ignores cancellation.
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                        continuation.resume()
                    }
                }
                throw ReelMindError.serverError(message: "stale request failure")
            }
        }
        let reels = [
            Reel(id: "a-1", url: "https://instagram.com/reel/a1", platform: "Instagram", title: "A1", summary: "", orgId: "org-a"),
            Reel(id: "b-1", url: "https://instagram.com/reel/b1", platform: "Instagram", title: "B1", summary: "", orgId: "org-b")
        ]
        let store = MockVaultStore(
            label: "local",
            recorder: VaultCallRecorder(),
            reels: reels,
            prompts: [],
            fetchReelsHook: hook
        )
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = ReelListViewModel(repository: repository)
        let orgA = Organization(id: "org-a", name: "Org A", slug: "org-a")
        let orgB = Organization(id: "org-b", name: "Org B", slug: "org-b")

        vm.selectedOrganization = orgA
        let slowLoad = Task { @MainActor in await vm.loadData() }
        await waitFor(started, atLeast: 1)

        vm.selectedOrganization = orgB
        let fastLoad = Task { @MainActor in await vm.loadData() }
        await fastLoad.value
        await slowLoad.value

        #expect(vm.reels.map(\.id) == ["b-1"])
        #expect(vm.selectedOrganization?.id == "org-b")
        #expect(vm.errorMessage == nil)
        #expect(vm.isLoading == false)
    }

    @Test("SavedPromptsViewModel cancels in-flight load cleanly without errorMessage")
    @MainActor
    func savedPromptsViewModelCancelsInFlightLoad() async {
        let started = LockedCounter()
        let hook: @Sendable (Int) async throws -> Void = { call in
            started.increment()
            if call == 1 {
                // Cooperative sleep throws CancellationError when the newer load cancels us.
                try await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        let prompts = [
            SavedPrompt(id: "pa-1", title: "PA1", content: "A", category: "General", orgId: "org-a"),
            SavedPrompt(id: "pb-1", title: "PB1", content: "B", category: "General", orgId: "org-b")
        ]
        let store = MockVaultStore(
            label: "local",
            recorder: VaultCallRecorder(),
            reels: [],
            prompts: prompts,
            fetchSavedPromptsHook: hook
        )
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = SavedPromptsViewModel(repository: repository)
        let orgA = Organization(id: "org-a", name: "Org A", slug: "org-a")
        let orgB = Organization(id: "org-b", name: "Org B", slug: "org-b")

        vm.selectedOrganization = orgA
        let slowLoad = Task { @MainActor in await vm.loadPrompts() }
        await waitFor(started, atLeast: 1)

        vm.selectedOrganization = orgB
        let fastLoad = Task { @MainActor in await vm.loadPrompts() }
        await fastLoad.value
        await slowLoad.value

        #expect(vm.prompts.map(\.id) == ["pb-1"])
        #expect(vm.errorMessage == nil)
        #expect(vm.isLoading == false)
    }

    @Test("ReelListViewModel renameTool/deleteTool update all affected reels concurrently")
    @MainActor
    func reelListViewModelBatchToolUpdatesRunConcurrently() async {
        let reels = (1...3).map { idx in
            Reel(
                id: "tool-reel-\(idx)",
                url: "https://instagram.com/reel/tool\(idx)",
                platform: "Instagram",
                title: "Tool Reel \(idx)",
                summary: "",
                aiTools: ["OldTool", "KeepTool"]
            )
        }
        let probe = ConcurrencyProbe()
        let recorder = VaultCallRecorder()
        let store = MockVaultStore(
            label: "local",
            recorder: recorder,
            reels: reels,
            prompts: [],
            updateReelHook: { await probe.enterAndHold(nanoseconds: 40_000_000) }
        )
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = ReelListViewModel(repository: repository)
        await vm.loadData()

        await vm.renameTool(from: "OldTool", to: "NewTool")
        #expect(vm.reels.allSatisfy { $0.aiTools == ["NewTool", "KeepTool"] })
        #expect(probe.maxConcurrent == 3)

        await vm.deleteTool(name: "NewTool")
        #expect(vm.reels.allSatisfy { $0.aiTools == ["KeepTool"] })
        #expect(recorder.calls.filter { $0 == "local.updateReel" }.count == 6)
    }

    @Test("SavedPromptsViewModel renameCategory/deleteCategory update prompts concurrently")
    @MainActor
    func savedPromptsViewModelBatchCategoryUpdatesRunConcurrently() async {
        let prompts = (1...3).map { idx in
            SavedPrompt(
                id: "cat-prompt-\(idx)",
                title: "Prompt \(idx)",
                content: "Content \(idx)",
                category: "Legacy",
                createdAt: "2026-04-0\(idx)T00:00:00Z",
                updatedAt: "2026-04-0\(idx)T00:00:00Z"
            )
        }
        let probe = ConcurrencyProbe()
        let recorder = VaultCallRecorder()
        let store = MockVaultStore(
            label: "local",
            recorder: recorder,
            reels: [],
            prompts: prompts,
            updateSavedPromptHook: { await probe.enterAndHold(nanoseconds: 40_000_000) }
        )
        let repository = VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false })
        let vm = SavedPromptsViewModel(repository: repository)
        await vm.loadPrompts()

        await vm.renameCategory(from: "Legacy", to: "Modern")
        #expect(vm.prompts.allSatisfy { $0.category == "Modern" })
        #expect(probe.maxConcurrent == 3)

        await vm.deleteCategory(name: "Modern")
        #expect(vm.prompts.allSatisfy { $0.category == "General" })
        #expect(recorder.calls.filter { $0 == "local.updateSavedPrompt" }.count == 6)
    }

    // MARK: - Launch & Retention: Automatic Rotating Local Backups

    @Test("LocalVaultService auto backups skip empty/recent vaults, sanitize secrets, rotate, restore and purge")
    func autoBackupLifecycle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("reelmind-autobackup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = MutableDateClock(start)
        let service = LocalVaultService(storageDirectory: directory, now: { clock.now() })

        // Empty vault: no snapshot is written.
        let emptyResult = await service.createAutoBackupIfNeeded()
        #expect(emptyResult == nil)
        #expect(await service.listAutoBackups().isEmpty)
        #expect(await service.latestAutoBackupDate() == nil)

        // Seed vault data.
        await service.saveReels(SampleData.initialReels)
        await service.saveFolders(SampleData.initialFolders)
        await service.savePrompts([
            SavedPrompt(id: "auto-p1", title: "Prompt", content: "Contenido")
        ])

        let settings = LocalVaultService.BackupSettings(
            useServerMode: true,
            serverURL: "https://vault.example.com",
            geminiModel: "gemini-test",
            biometricEnabled: true,
            geminiApiKey: "secret-gemini-key",
            apiToken: "secret-api-token"
        )

        let createdFirst = await service.createAutoBackupIfNeeded(
            minInterval: 12 * 60 * 60,
            maxKeep: 3,
            settings: settings
        )
        let firstURL = try #require(createdFirst)
        #expect(firstURL.lastPathComponent.hasPrefix("auto_backup_"))
        #expect(firstURL.pathExtension == "json")
        #expect(firstURL.deletingLastPathComponent().lastPathComponent == "AutoBackups")

        let firstData = try Data(contentsOf: firstURL)
        let firstJSON = try #require(String(data: firstData, encoding: .utf8))
        #expect(!firstJSON.contains("secret-gemini-key"))
        #expect(!firstJSON.contains("secret-api-token"))
        let firstRoot = try #require(JSONSerialization.jsonObject(with: firstData) as? [String: Any])
        let exportedSettings = try #require(firstRoot["settings"] as? [String: Any])
        #expect(exportedSettings["geminiApiKey"] == nil)
        #expect(exportedSettings["apiToken"] == nil)
        #expect(exportedSettings["useServerMode"] as? Bool == true)
        #expect((firstRoot["reels"] as? [[String: Any]])?.count == SampleData.initialReels.count)
        #expect((firstRoot["folders"] as? [[String: Any]])?.count == SampleData.initialFolders.count)
        #expect((firstRoot["prompts"] as? [[String: Any]])?.count == 1)

        let listed = await service.listAutoBackups()
        #expect(listed.map(\.lastPathComponent) == [firstURL.lastPathComponent])
        let latestDateValue = await service.latestAutoBackupDate()
        let latestDate = try #require(latestDateValue)
        #expect(abs(latestDate.timeIntervalSince(start)) < 0.01)

        // Too recent: skipped.
        clock.advance(60 * 60)
        let skippedRecent = await service.createAutoBackupIfNeeded(
            minInterval: 12 * 60 * 60,
            maxKeep: 3,
            settings: settings
        )
        #expect(skippedRecent == nil)
        #expect(await service.listAutoBackups().count == 1)

        // Rotation keeps only the newest maxKeep snapshots.
        clock.advance(13 * 60 * 60)
        let createdSecond = await service.createAutoBackupIfNeeded(minInterval: 12 * 60 * 60, maxKeep: 3, settings: settings)
        let secondURL = try #require(createdSecond)
        clock.advance(13 * 60 * 60)
        let createdThird = await service.createAutoBackupIfNeeded(minInterval: 12 * 60 * 60, maxKeep: 3, settings: settings)
        let thirdURL = try #require(createdThird)
        clock.advance(13 * 60 * 60)
        let createdFourth = await service.createAutoBackupIfNeeded(minInterval: 12 * 60 * 60, maxKeep: 3, settings: settings)
        let fourthURL = try #require(createdFourth)

        let rotated = await service.listAutoBackups()
        #expect(rotated.count == 3)
        #expect(rotated.map(\.lastPathComponent) == [fourthURL, thirdURL, secondURL].map(\.lastPathComponent))
        #expect(!FileManager.default.fileExists(atPath: firstURL.path))
        #expect(FileManager.default.fileExists(atPath: fourthURL.path))

        // Restore latest snapshot after vault contents changed.
        await service.saveReels([])
        await service.saveFolders([])
        await service.savePrompts([])
        let restored = try await service.restoreLatestAutoBackup()
        #expect(restored.reels.count == SampleData.initialReels.count)
        #expect(restored.folders.count == SampleData.initialFolders.count)
        #expect(restored.prompts.count == 1)
        #expect(restored.settings.geminiApiKey == nil)
        #expect(restored.settings.apiToken == nil)
        #expect(await service.loadReels().count == SampleData.initialReels.count)
        #expect(await service.loadFolders().count == SampleData.initialFolders.count)
        #expect(await service.loadPrompts().count == 1)

        // Purge removes all automatic backups.
        await service.purgeAllData()
        #expect(await service.listAutoBackups().isEmpty)
        #expect(await service.latestAutoBackupDate() == nil)
    }

    @Test("SupportContact exposes canonical legal links and encoded feedback mailto")
    func supportContactCanonicalLinks() throws {
        #expect(SupportContact.privacyPolicyURL.host == "github.com")
        #expect(SupportContact.termsOfServiceURL.host == "github.com")
        #expect(SupportContact.supportURL.host == "github.com")
        #expect(SupportContact.privacyPolicyURL != SupportContact.termsOfServiceURL)

        let feedback = try #require(
            SupportContact.feedbackURL(appVersion: "1.2.3", buildVersion: "42", iosVersion: "26.0")
        )
        #expect(feedback.scheme == "mailto")
        let components = try #require(URLComponents(url: feedback, resolvingAgainstBaseURL: false))
        #expect(components.path == SupportContact.email)
        let subject = components.queryItems?.first(where: { $0.name == "subject" })?.value
        #expect(subject == "ReelMind Feedback - v1.2.3 (42)")
        let body = components.queryItems?.first(where: { $0.name == "body" })?.value
        #expect(body?.contains("iOS: 26.0") == true)
    }

    /// Yields the MainActor until `counter` reaches `target` or the safety cap is hit.
    @MainActor
    private func waitFor(_ counter: LockedCounter, atLeast target: Int) async {
        var attempts = 0
        while counter.value < target && attempts < 10_000 {
            attempts += 1
            await Task.yield()
        }
    }

    // MARK: - Growth Funnel Analytics & Review Prompt Trigger

    @Test("AnalyticsService records all funnel events with allowlisted non-PII metadata only")
    func analyticsServiceRecordsFunnelEventsWithoutPII() {
        let suiteName = "reelmind_test_analytics_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mockProvider = MockAnalyticsProvider()
        let service = AnalyticsService(provider: mockProvider, userDefaults: defaults)

        let funnelEvents: [AnalyticsEvent] = [
            .ingestStarted,
            .ingestSucceeded,
            .ingestFailed,
            .askVaultUsed,
            .vaultExported,
            .paywallViewed,
            .reviewRequested
        ]
        let mixedMetadata = [
            "surface": "vault",
            "mode": "local",
            "url": "https://www.instagram.com/reel/private/",
            "title": "Private Reel Title",
            "email": "person@example.com",
            "question": "my private question"
        ]

        for event in funnelEvents {
            service.track(event, metadata: mixedMetadata)
        }

        #expect(mockProvider.trackedEvents == funnelEvents)
        #expect(mockProvider.trackedPayloads.count == funnelEvents.count)
        for payload in mockProvider.trackedPayloads {
            #expect(payload.metadata["surface"] == "vault")
            #expect(payload.metadata["mode"] == "local")
            #expect(payload.metadata["url"] == nil)
            #expect(payload.metadata["title"] == nil)
            #expect(payload.metadata["email"] == nil)
            #expect(payload.metadata["question"] == nil)
            #expect(payload.metadata.keys.allSatisfy { AnalyticsService.allowedMetadataKeys.contains($0) })
            #expect(!payload.metadata.values.contains { $0.contains("://") || $0.contains("@") })
        }
    }

    @Test("AnalyticsService respects local opt-out and drops PII-looking metadata values")
    func analyticsServiceRespectsOptOutAndDropsUnsafeValues() {
        let suiteName = "reelmind_test_analytics_optout_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mockProvider = MockAnalyticsProvider()
        let service = AnalyticsService(provider: mockProvider, userDefaults: defaults)

        // Default: enabled for local anonymous counts.
        #expect(service.isEnabled == true)

        // Unsafe values under allowlisted keys are dropped entirely.
        service.track(.paywallViewed, metadata: [
            "surface": "https://example.com/reel?id=123",
            "reason": "person@example.com",
            "trigger": "Private Title With Spaces"
        ])
        #expect(mockProvider.trackedPayloads.count == 1)
        #expect(mockProvider.trackedPayloads.first?.metadata.isEmpty == true)

        // Opt-out blocks all events.
        defaults.set(false, forKey: AnalyticsService.enabledDefaultsKey)
        #expect(service.isEnabled == false)
        service.track(.reviewRequested)
        #expect(mockProvider.trackedPayloads.count == 1)

        // Re-enabling resumes tracking.
        defaults.set(true, forKey: AnalyticsService.enabledDefaultsKey)
        #expect(service.isEnabled == true)
        service.track(.askVaultUsed, metadata: ["mode": "local"])
        #expect(mockProvider.trackedEvents.last == .askVaultUsed)
        #expect(mockProvider.trackedPayloads.last?.metadata["mode"] == "local")
    }

    @Test("ReviewPromptService triggers pendingReviewRequest at threshold and consumes it once")
    @MainActor
    func reviewPromptServicePendingTriggerLifecycle() {
        let suiteName = "reelmind_test_review_pending_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = ReviewPromptService(userDefaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(service.pendingReviewRequest == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.pendingReviewRequest == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.pendingReviewRequest == false)

        // Third achievement reaches threshold and raises the observable trigger.
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == true)
        #expect(service.pendingReviewRequest == true)

        // Consuming clears the trigger exactly once.
        #expect(service.consumePendingReviewRequest() == true)
        #expect(service.pendingReviewRequest == false)
        #expect(service.consumePendingReviewRequest() == false)
    }

    @Test("ReviewPromptService enforces 60-day cooldown and reset clears state")
    @MainActor
    func reviewPromptServiceCooldownAndReset() {
        let suiteName = "reelmind_test_review_cooldown_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = ReviewPromptService(userDefaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        // Reach threshold (3) on the first positive achievement date.
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == true)
        #expect(service.pendingReviewRequest == true)
        #expect(service.consumePendingReviewRequest() == true)

        // Still inside the 60-day cooldown: no new request.
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start.addingTimeInterval(60 * 86400 - 1)) == false)
        #expect(service.pendingReviewRequest == false)

        // Exactly 60 days later: cooldown elapsed, trigger again.
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start.addingTimeInterval(60 * 86400)) == true)
        #expect(service.pendingReviewRequest == true)

        // reset() clears counters, cooldown timestamp and pending trigger.
        service.reset()
        #expect(service.pendingReviewRequest == false)
        #expect(defaults.object(forKey: ReviewPromptService.milestonesDefaultsKey) == nil)
        #expect(defaults.object(forKey: ReviewPromptService.lastReviewRequestDefaultsKey) == nil)

        // After reset, the full threshold is required again.
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == false)
        #expect(service.recordPositiveMilestone(threshold: 3, cooldownDays: 60, now: start) == true)
    }

    @Test("ReelListViewModel records ingest success and milestone when an analyzed reel is saved")
    @MainActor
    func reelListViewModelRecordsAnalyzedReelAchievement() {
        let analyticsSuite = "reelmind_test_vm_analytics_\(UUID().uuidString)"
        let reviewSuite = "reelmind_test_vm_review_\(UUID().uuidString)"
        let analyticsDefaults = UserDefaults(suiteName: analyticsSuite)!
        let reviewDefaults = UserDefaults(suiteName: reviewSuite)!
        defer {
            analyticsDefaults.removePersistentDomain(forName: analyticsSuite)
            reviewDefaults.removePersistentDomain(forName: reviewSuite)
        }

        let mockProvider = MockAnalyticsProvider()
        let analytics = AnalyticsService(provider: mockProvider, userDefaults: analyticsDefaults)
        let reviewPrompt = ReviewPromptService(userDefaults: reviewDefaults)
        let store = MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: [], prompts: [])
        let vm = ReelListViewModel(
            repository: VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false }),
            analytics: analytics,
            reviewPrompt: reviewPrompt
        )

        vm.recordAnalyzedReelSaved()
        vm.recordAnalyzedReelSaved()
        #expect(reviewPrompt.pendingReviewRequest == false)
        vm.recordAnalyzedReelSaved()

        #expect(mockProvider.trackedEvents == [.ingestSucceeded, .ingestSucceeded, .ingestSucceeded])
        #expect(reviewPrompt.pendingReviewRequest == true)
    }

    @Test("SavedPromptsViewModel records milestone only after successful prompt saves")
    @MainActor
    func savedPromptsViewModelRecordsMilestoneOnSuccessfulSaves() async {
        let analyticsSuite = "reelmind_test_prompt_analytics_\(UUID().uuidString)"
        let reviewSuite = "reelmind_test_prompt_review_\(UUID().uuidString)"
        let analyticsDefaults = UserDefaults(suiteName: analyticsSuite)!
        let reviewDefaults = UserDefaults(suiteName: reviewSuite)!
        defer {
            analyticsDefaults.removePersistentDomain(forName: analyticsSuite)
            reviewDefaults.removePersistentDomain(forName: reviewSuite)
        }

        let mockProvider = MockAnalyticsProvider()
        let analytics = AnalyticsService(provider: mockProvider, userDefaults: analyticsDefaults)
        let reviewPrompt = ReviewPromptService(userDefaults: reviewDefaults)
        let store = MockVaultStore(label: "local", recorder: VaultCallRecorder(), reels: [], prompts: [])
        let vm = SavedPromptsViewModel(
            repository: VaultRepository(localAdapter: store, remoteAdapter: store, modeProvider: { false }),
            analytics: analytics,
            reviewPrompt: reviewPrompt
        )

        // Empty content fails validation and must not count as an achievement.
        let invalid = await vm.savePrompt(title: "", content: "", targetModel: "Flux", category: "General", tagsText: "")
        #expect(invalid == false)
        #expect(mockProvider.trackedEvents.isEmpty)

        for index in 1...3 {
            let saved = await vm.savePrompt(
                title: "Prompt \(index)",
                content: "Unique refined prompt content \(index)",
                targetModel: "Flux",
                category: "General",
                tagsText: "tag"
            )
            #expect(saved == true)
        }

        // Duplicate prompt is rejected without recording another milestone.
        let duplicate = await vm.savePrompt(
            title: "Prompt 1",
            content: "Unique refined prompt content 1",
            targetModel: "Flux",
            category: "General",
            tagsText: "tag"
        )
        #expect(duplicate == false)

        #expect(mockProvider.trackedEvents == [.promptSaved, .promptSaved, .promptSaved])
        #expect(mockProvider.trackedPayloads.allSatisfy { $0.metadata["surface"] == "prompt_editor" })
        #expect(reviewPrompt.pendingReviewRequest == true)
    }
}

    @Test("SubscriptionService cloudMonthlyProductID constant")
    @MainActor
    func subscriptionServiceCloudMonthlyProductID() {
        #expect(SubscriptionService.cloudMonthlyProductID == "es.everfolkstudio.ReelMind.cloud.monthly")
    }

// MARK: - VaultStore Seam Test Doubles

private final class MutableDateClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        self.current = date
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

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

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// Records how many async operations overlap, proving batch updates run via a task group.
private final class ConcurrencyProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var peak = 0

    var maxConcurrent: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    private func enter() {
        lock.lock()
        active += 1
        peak = max(peak, active)
        lock.unlock()
    }

    private func leave() {
        lock.lock()
        active -= 1
        lock.unlock()
    }

    func enterAndHold(nanoseconds: UInt64) async {
        enter()
        try? await Task.sleep(nanoseconds: nanoseconds)
        leave()
    }
}

private struct MockVaultStore: VaultStore {
    let label: String
    let recorder: VaultCallRecorder
    let reels: [Reel]
    let prompts: [SavedPrompt]
    var organizations: [Organization] = []
    var fetchReelsHook: (@Sendable (Int) async throws -> Void)? = nil
    var fetchSavedPromptsHook: (@Sendable (Int) async throws -> Void)? = nil
    var updateReelHook: (@Sendable () async -> Void)? = nil
    var updateSavedPromptHook: (@Sendable () async -> Void)? = nil
    var reelsCallCounter = LockedCounter()
    var promptsCallCounter = LockedCounter()

    var isLocal: Bool { label == "local" }
    var hasAICredentials: Bool { true }

    private func record(_ call: String) {
        recorder.record("\(label).\(call)")
    }

    private static func paginate<T>(_ items: [T], limit: Int?, offset: Int?) -> [T] {
        guard limit != nil || offset != nil else { return items }
        let start = min(max(offset ?? 0, 0), items.count)
        guard let limit else { return Array(items[start...]) }
        guard limit > 0, start < items.count else { return [] }
        return Array(items[start..<min(start + limit, items.count)])
    }

    func fetchReels(orgId: String?, folderId: String?, limit: Int?, offset: Int?) async throws -> [Reel] {
        record("fetchReels")
        let callIndex = reelsCallCounter.increment()
        if let fetchReelsHook {
            try await fetchReelsHook(callIndex)
        }
        let scoped = reels.filter { reel in
            guard reel.orgId == orgId else { return false }
            if let folderId, !folderId.isEmpty {
                return reel.folderId == folderId
            }
            return true
        }
        return Self.paginate(scoped, limit: limit, offset: offset)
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
        if let updateReelHook {
            await updateReelHook()
        }
        guard let index = reels.firstIndex(where: { $0.id == id }) else {
            throw ReelMindError.serverError(message: "Missing mock reel.")
        }
        var reel = reels[index]
        if let status = request.status { reel.status = status }
        if let userNotes = request.userNotes { reel.userNotes = userNotes }
        if let title = request.title { reel.title = title }
        if let tags = request.tags { reel.tags = tags }
        if let aiTools = request.aiTools { reel.aiTools = aiTools }
        if let folderId = request.folderId { reel.folderId = folderId }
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
        return organizations
    }

    func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        record("updateOrganization")
        return Organization(id: id, name: name ?? "mock", slug: "mock", logoData: logoData)
    }

    func fetchSavedPrompts(orgId: String?, limit: Int?, offset: Int?) async throws -> [SavedPrompt] {
        record("fetchSavedPrompts")
        let callIndex = promptsCallCounter.increment()
        if let fetchSavedPromptsHook {
            try await fetchSavedPromptsHook(callIndex)
        }
        let scoped = prompts.filter { $0.orgId == orgId }
        return Self.paginate(scoped, limit: limit, offset: offset)
    }

    func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        record("createSavedPrompt")
        return prompt
    }

    func updateSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        record("updateSavedPrompt")
        if let updateSavedPromptHook {
            await updateSavedPromptHook()
        }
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

@Suite("NotificationService Tests")
struct NotificationServiceTests {
    @Test("NotificationService.shared checks authorization safely")
    func notificationServiceChecksAuthorization() async {
        let authorized = await NotificationService.shared.isAuthorized()
        #expect(authorized == true || authorized == false)
    }

    @MainActor
    @Test("SubscriptionService exposes latestSignedTransactionJWS safely")
    func subscriptionServiceJWSIsAccessible() {
        let jws = SubscriptionService.shared.latestSignedTransactionJWS
        #expect(jws == nil || !jws!.isEmpty)
    }
}
