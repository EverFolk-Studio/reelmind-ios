import Foundation

@MainActor
public final class HiddenContentStore: Sendable {
    public static let shared = HiddenContentStore()

    private let userDefaults: UserDefaults
    private let appGroupIdentifier = "group.es.everfolkstudio.ReelMind"

    private init() {
        self.userDefaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    // MARK: - Persistent Storage

    private var storedHiddenReelIDs: Set<String> {
        get {
            guard let data = userDefaults.data(forKey: "reelmind_hidden_reel_ids"),
                  let decoded = try? JSONDecoder().decode(Set<String>.self, from: data)
            else { return [] }
            return decoded
        }
        set {
            let encoded = try? JSONEncoder().encode(newValue)
            userDefaults.set(encoded, forKey: "reelmind_hidden_reel_ids")
            userDefaults.synchronize()
        }
    }

    // MARK: - Public API

    /// Returns the set of hidden reel IDs.
    public func hiddenReelIDs() -> Set<String> {
        storedHiddenReelIDs
    }

    /// Hide a reel by its ID. Persists the ID in UserDefaults.
    public func hideReel(id: String) {
        var current = storedHiddenReelIDs
        current.insert(id)
        self.storedHiddenReelIDs = current
    }

    /// Remove all hidden reel IDs, effectively unhiding all reels.
    public func unhideAll() {
        storedHiddenReelIDs = []
    }

    /// Check if a given reel ID is currently hidden.
    public func isHidden(id: String) -> Bool {
        storedHiddenReelIDs.contains(id)
    }
}