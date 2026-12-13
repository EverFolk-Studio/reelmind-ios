import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@Observable
@MainActor
public final class ReelDetailViewModel {
    public var reel: Reel
    public var folders: [Folder] = []
    public var userNotes: String
    public var isSaving: Bool = false
    public var errorMessage: String? = nil
    public var showCopiedAlert: Bool = false

    private let repository: VaultRepository

    public init(reel: Reel, repository: VaultRepository = .shared) {
        self.reel = reel
        self.userNotes = reel.userNotes
        self.repository = repository
    }

    @discardableResult
    public func saveNotes() async -> Bool {
        guard userNotes != reel.userNotes else { return true }
        isSaving = true
        errorMessage = nil
        let update = ReelUpdateRequest(userNotes: userNotes)
        var didSave = false
        do {
            let updated = try await repository.updateReel(id: reel.id, update: update)
            self.reel = updated
            didSave = true
        } catch {
            self.errorMessage = "Could not save notes: \(error.localizedDescription)"
        }
        isSaving = false
        return didSave
    }

    public func updateStatus(to newStatus: String) async {
        isSaving = true
        errorMessage = nil
        let update = ReelUpdateRequest(status: newStatus)
        do {
            let updated = try await repository.updateReel(id: reel.id, update: update)
            self.reel = updated
        } catch {
            self.errorMessage = "Could not update status: \(error.localizedDescription)"
        }
        isSaving = false
    }

    public func loadFolders() async {
        self.folders = (try? await repository.fetchFolders(orgId: reel.orgId)) ?? []
    }

    public func updateFolder(to folderId: String?) async {
        isSaving = true
        errorMessage = nil
        let update = ReelUpdateRequest(folderId: folderId ?? "")
        do {
            let updated = try await repository.updateReel(id: reel.id, update: update)
            self.reel = updated
        } catch {
            self.errorMessage = "Could not update folder: \(error.localizedDescription)"
        }
        isSaving = false
    }

    public func updateTools(to tools: [String]) async {
        isSaving = true
        errorMessage = nil
        let clean = tools
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let update = ReelUpdateRequest(aiTools: clean)
        do {
            let updated = try await repository.updateReel(id: reel.id, update: update)
            self.reel = updated
        } catch {
            self.errorMessage = "No se pudieron actualizar las herramientas: \(error.localizedDescription)"
        }
        isSaving = false
    }

    public func copyToClipboard(text: String) {
        UIPasteboard.general.setItems(
            [[UTType.plainText.identifier: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(120)
            ]
        )
        showCopiedAlert = true
    }
}
