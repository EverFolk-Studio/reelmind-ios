import Foundation

/// Pure, dependency-free domain helpers shared by the prompt, reel and folder view models.
///
/// Keeping normalization, duplicate detection and "non-empty" filtering here removes the
/// repeated logic that previously lived in `SavedPromptsViewModel`, `ReelListViewModel` and
/// `FolderFilterBar`. Every helper is a pure function so it can be unit tested in isolation.
public enum VaultCatalog: Sendable {
    // MARK: - Prompt normalization

    /// Collapses whitespace, trims and lowercases text so it can be compared reliably.
    static func normalizedText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Canonical key for a prompt's language pair.
    ///
    /// Returns the normalized Spanish text when there is no English counterpart, the
    /// normalized English text when there is no Spanish content, and both joined by a
    /// unit separator when the prompt is bilingual. This lets the same prompt be detected
    /// regardless of which language field it was stored in.
    public static func normalizedPromptKey(spanish: String, english: String) -> String {
        let normalizedSpanish = normalizedText(spanish)
        let normalizedEnglish = normalizedText(english)
        switch (normalizedSpanish.isEmpty, normalizedEnglish.isEmpty) {
        case (true, true):
            return ""
        case (false, true):
            return normalizedSpanish
        case (true, false):
            return normalizedEnglish
        case (false, false):
            return normalizedSpanish + "\u{1F}" + normalizedEnglish
        }
    }

    // MARK: - Prompt deduplication

    /// Whether `candidate` is already represented in `list`.
    ///
    /// Preserves the historical matching rules: identical content, identical English
    /// content, or identical title. `excludingId` skips the record being edited.
    public static func isDuplicatePrompt(
        _ candidate: SavedPrompt,
        in list: [SavedPrompt],
        excludingId: String? = nil
    ) -> Bool {
        firstDuplicatePrompt(of: candidate, in: list, excludingId: excludingId) != nil
    }

    /// Returns the first prompt in `list` that matches `candidate`, if any.
    public static func firstDuplicatePrompt(
        of candidate: SavedPrompt,
        in list: [SavedPrompt],
        excludingId: String? = nil
    ) -> SavedPrompt? {
        list.first { existing in
            if let excludingId, existing.id == excludingId { return false }
            return promptsMatch(candidate, existing)
        }
    }

    /// Cross-vault existence check: is this prompt already present in the target vault?
    public static func hasCounterpart(prompt: SavedPrompt, in targetPrompts: [SavedPrompt]) -> Bool {
        isDuplicatePrompt(prompt, in: targetPrompts)
    }

    private static func promptsMatch(_ candidate: SavedPrompt, _ existing: SavedPrompt) -> Bool {
        let candidateContentKey = normalizedPromptKey(spanish: candidate.content, english: "")
        let candidateEnglishKey = normalizedPromptKey(spanish: "", english: candidate.englishContent)
        let candidateTitleKey = normalizedPromptKey(spanish: candidate.title, english: "")

        if !candidateContentKey.isEmpty,
           candidateContentKey == normalizedPromptKey(spanish: existing.content, english: "") {
            return true
        }
        if !candidateEnglishKey.isEmpty,
           !existing.englishContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           candidateEnglishKey == normalizedPromptKey(spanish: "", english: existing.englishContent) {
            return true
        }
        if !candidateTitleKey.isEmpty,
           candidateTitleKey == normalizedPromptKey(spanish: existing.title, english: "") {
            return true
        }

        // Bilingual match: same text stored in the opposite language field is still a duplicate.
        let candidateKey = normalizedPromptKey(spanish: candidate.content, english: candidate.englishContent)
        let existingKey = normalizedPromptKey(spanish: existing.content, english: existing.englishContent)
        return !candidateKey.isEmpty && candidateKey == existingKey
    }

    // MARK: - Reel deduplication

    /// Whether a reel with the same normalized URL already exists in `list`.
    public static func isDuplicateReel(
        url: String,
        in list: [Reel],
        excludingId: String? = nil
    ) -> Bool {
        let targetURL = URLValidator.normalizedURL(url)
        return list.contains { reel in
            if let excludingId, reel.id == excludingId { return false }
            return URLValidator.normalizedURL(reel.url) == targetURL
        }
    }

    /// Cross-vault existence check: is this reel already present in the target vault?
    public static func hasCounterpart(reel: Reel, in targetReels: [Reel]) -> Bool {
        isDuplicateReel(url: reel.url, in: targetReels)
    }

    // MARK: - Non-empty filtering

    /// Keeps only the categories whose count is greater than zero, preserving input order
    /// and removing case-insensitive/whitespace duplicates.
    public static func nonEmptyCategories(allCategories: [String], counts: [String: Int]) -> [String] {
        var normalizedCounts: [String: Int] = [:]
        for (name, count) in counts {
            let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            normalizedCounts[key, default: 0] += count
        }

        var result: [String] = []
        var seen = Set<String>()
        for name in allCategories {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            guard normalizedCounts[key, default: 0] > 0 else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// A folder is shown when it actually contains reels (directly or in descendants).
    public static func isNonEmptyFolder(_ folder: Folder) -> Bool {
        folder.totalReelCount > 0
    }

    /// Filters out folders with no reels while preserving the original order.
    public static func nonEmptyFolders(_ folders: [Folder]) -> [Folder] {
        folders.filter(isNonEmptyFolder)
    }
}
