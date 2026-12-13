import Foundation
import Observation

@Observable
@MainActor
public final class IngestionViewModel {
    public var urlInput: String = ""
    public var selectedFolderId: String? = nil
    public var orgId: String? = nil
    public var isAnalyzing: Bool = false
    public var analyzedReel: Reel? = nil
    public var errorMessage: String? = nil

    private let repository: VaultRepository

    public init(repository: VaultRepository = .shared) {
        self.repository = repository
    }

    public func analyze() async -> Bool {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Please enter or paste a valid link from Instagram, TikTok, YouTube or X."
            return false
        }

        if let validationError = URLValidator.validateIngestionURL(trimmed) {
            errorMessage = validationError
            return false
        }

        isAnalyzing = true
        errorMessage = nil
        analyzedReel = nil

        let targetNorm = URLValidator.normalizedURL(trimmed)
        if let existing = try? await repository.fetchReels(orgId: orgId),
           let dup = existing.first(where: { URLValidator.normalizedURL($0.url) == targetNorm }) {
            self.errorMessage = "Este reel ya está guardado en este espacio: «\(dup.title)»."
            self.isAnalyzing = false
            return false
        }

        do {
            let result = try await repository.analyzeReel(url: trimmed, folderId: selectedFolderId, orgId: orgId)
            if result.isDuplicate == true {
                self.errorMessage = "Este reel ya estaba guardado en tu bóveda: «\(result.title)»."
                self.isAnalyzing = false
                return false
            }
            self.analyzedReel = result
            self.isAnalyzing = false
            return true
        } catch {
            self.errorMessage = error.localizedDescription
            self.isAnalyzing = false
            return false
        }
    }

    public func reset() {
        urlInput = ""
        analyzedReel = nil
        errorMessage = nil
        isAnalyzing = false
    }
}
