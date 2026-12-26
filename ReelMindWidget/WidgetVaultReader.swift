import Foundation

// MARK: - WidgetVaultSnapshot: Sendable struct for WidgetKit

public struct WidgetVaultSnapshot: Sendable {
    public let reelsCount: Int
    public let promptsCount: Int
    public let latestReelTitle: String?
    public let latestReelTools: [String]
    public let featuredPromptTitle: String?
    public let featuredPromptText: String?

    public init(
        reelsCount: Int = 0,
        promptsCount: Int = 0,
        latestReelTitle: String? = nil,
        latestReelTools: [String] = [],
        featuredPromptTitle: String? = nil,
        featuredPromptText: String? = nil
    ) {
        self.reelsCount = reelsCount
        self.promptsCount = promptsCount
        self.latestReelTitle = latestReelTitle
        self.latestReelTools = latestReelTools
        self.featuredPromptTitle = featuredPromptTitle
        self.featuredPromptText = featuredPromptText
    }
}

// MARK: - WidgetVaultReader: reads from shared App Group container

private enum VaultReaderError: Error {
    case containerNotFound
    case decodingFailed(Error)
    case fileNotFound
}

enum WidgetVaultReader {

    private static let appGroupIdentifier = "group.es.everfolkstudio.ReelMind"
    private static let reelsFileName = "reels_vault.json"
    private static let promptsFileName = "saved_prompts_vault.json"

    static func loadSnapshot() -> WidgetVaultSnapshot {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        )?.appendingPathComponent("ReelMind") else {
            return WidgetVaultSnapshot()
        }

        // Load reels info
        let reelsURL = containerURL.appendingPathComponent(reelsFileName)
        var reelsCount = 0
        var latestReelTitle: String?
        var latestReelTools: [String] = []

        if FileManager.default.fileExists(atPath: reelsURL.path) {
            do {
                let data = try Data(contentsOf: reelsURL)
                // Decode using JSONSerialization to avoid importing ReelMind models
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let reelsArray = json["reels"] as? [[String: Any]],
                   !reelsArray.isEmpty {
                    reelsCount = reelsArray.count
                    let lastReel = reelsArray.last!
                    latestReelTitle = lastReel["title"] as? String
                    latestReelTools = (lastReel["aiTools"] as? [String]) ?? []
                } else {
                    // Fallback: try array directly
                    if let reelsArray = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                       !reelsArray.isEmpty {
                        reelsCount = reelsArray.count
                        let lastReel = reelsArray.last!
                        latestReelTitle = lastReel["title"] as? String
                        latestReelTools = (lastReel["aiTools"] as? [String]) ?? []
                    }
                }
            } catch {
                // Fall back to empty state on decode error
            }
        }

        // Load prompts info
        let promptsURL = containerURL.appendingPathComponent(promptsFileName)
        var promptsCount = 0
        var featuredPromptTitle: String?
        var featuredPromptText: String?

        if FileManager.default.fileExists(atPath: promptsURL.path) {
            do {
                let data = try Data(contentsOf: promptsURL)
                // Decode using JSONSerialization to avoid importing SavedPrompt model
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let promptsArray = json["prompts"] as? [[String: Any]],
                   !promptsArray.isEmpty {
                    promptsCount = promptsArray.count

                    // Strategy: prefer a prompt with isFavorite == true;
                    // if none, use first prompt and prioritize englishContent if non-empty, else content
                    let favoritePrompt = promptsArray.first(where: { dict in
                        (dict["isFavorite"] as? Bool) == true
                    })

                    let targetPrompt: [String: Any]

                    if let fp = favoritePrompt {
                        targetPrompt = fp
                    } else if let first = promptsArray.first {
                        targetPrompt = first
                    } else {
                        targetPrompt = [:]
                    }

                    featuredPromptTitle = targetPrompt["title"] as? String

                    // Prioritize englishContent if not empty, otherwise content
                    if let engText = targetPrompt["englishContent"] as? String,
                        !engText.isEmpty
                    {
                        featuredPromptText = engText
                    } else {
                        featuredPromptText = targetPrompt["content"] as? String
                    }
                } else {
                    // Fallback: try array directly
                    if let promptsArray = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                       !promptsArray.isEmpty {
                        promptsCount = promptsArray.count

                        let favoritePrompt = promptsArray.first(where: { dict in
                            (dict["isFavorite"] as? Bool) == true
                        })

                        let targetPrompt = favoritePrompt ?? promptsArray.first ?? [:]

                        featuredPromptTitle = targetPrompt["title"] as? String

                        if let engText = targetPrompt["englishContent"] as? String,
                            !engText.isEmpty
                        {
                            featuredPromptText = engText
                        } else {
                            featuredPromptText = targetPrompt["content"] as? String
                        }
                    }
                }
            } catch {
                // Fall back to empty state on decode error
            }
        }

        return WidgetVaultSnapshot(
            reelsCount: reelsCount,
            promptsCount: promptsCount,
            latestReelTitle: latestReelTitle,
            latestReelTools: latestReelTools,
            featuredPromptTitle: featuredPromptTitle,
            featuredPromptText: featuredPromptText
        )
    }
}