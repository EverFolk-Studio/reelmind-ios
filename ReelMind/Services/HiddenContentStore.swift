import Foundation

/// Persists moderation decisions (hidden reels and blocked authors) locally in the
/// shared App Group `UserDefaults`, so the app and its extensions agree on what to hide.
/// Supports App Store Guideline 1.2 (UGC reporting and blocking).
@MainActor
public final class HiddenContentStore: Sendable {
    public static let shared = HiddenContentStore()

    /// Posted whenever hidden reels or blocked authors change.
    public static let didChangeNotification = Notification.Name("HiddenContentStoreDidChange")

    private let userDefaults: UserDefaults
    private let appGroupIdentifier = "group.es.everfolkstudio.ReelMind"
    private let hiddenReelsKey = "reelmind_hidden_reel_ids"
    private let blockedAuthorsKey = "reelmind_blocked_authors"
    /// Cheap in-memory counter so cached filtered lists can detect external changes.
    public private(set) var revision: Int = 0

    private init() {
        self.userDefaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    private func notifyDidChange() {
        revision &+= 1
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    // MARK: - Persistent Storage

    private var storedHiddenReelIDs: Set<String> {
        get {
            guard let data = userDefaults.data(forKey: hiddenReelsKey),
                  let decoded = try? JSONDecoder().decode(Set<String>.self, from: data)
            else { return [] }
            return decoded
        }
        set {
            let encoded = try? JSONEncoder().encode(newValue)
            userDefaults.set(encoded, forKey: hiddenReelsKey)
            userDefaults.synchronize()
        }
    }

    private var storedBlockedAuthors: Set<String> {
        get {
            guard let data = userDefaults.data(forKey: blockedAuthorsKey),
                  let decoded = try? JSONDecoder().decode(Set<String>.self, from: data)
            else { return [] }
            return decoded
        }
        set {
            let encoded = try? JSONEncoder().encode(newValue)
            userDefaults.set(encoded, forKey: blockedAuthorsKey)
            userDefaults.synchronize()
        }
    }

    /// Normalizes author handles for case- and whitespace-insensitive comparisons.
    private func normalizedAuthor(_ author: String) -> String {
        author.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Hidden Reels

    /// Returns the set of hidden reel IDs.
    public func hiddenReelIDs() -> Set<String> {
        storedHiddenReelIDs
    }

    /// Hide a reel by its ID. Persists the ID in UserDefaults.
    public func hideReel(id: String) {
        var current = storedHiddenReelIDs
        current.insert(id)
        self.storedHiddenReelIDs = current
        notifyDidChange()
    }

    /// Remove all hidden reel IDs, effectively unhiding all reels.
    public func unhideAll() {
        storedHiddenReelIDs = []
        notifyDidChange()
    }

    /// Check if a given reel ID is currently hidden.
    public func isHidden(id: String) -> Bool {
        storedHiddenReelIDs.contains(id)
    }

    // MARK: - Blocked Authors (UGC Guideline 1.2)

    /// Returns the normalized set of blocked author handles.
    public var blockedAuthors: Set<String> {
        storedBlockedAuthors
    }

    /// Block an author by handle/name. Empty values are ignored.
    public func blockAuthor(_ author: String) {
        let key = normalizedAuthor(author)
        guard !key.isEmpty else { return }
        var current = storedBlockedAuthors
        current.insert(key)
        self.storedBlockedAuthors = current
        notifyDidChange()
    }

    /// Remove an author from the block list.
    public func unblockAuthor(_ author: String) {
        let key = normalizedAuthor(author)
        guard !key.isEmpty else { return }
        var current = storedBlockedAuthors
        current.remove(key)
        self.storedBlockedAuthors = current
        notifyDidChange()
    }

    /// Check whether an author is currently blocked (case-insensitive).
    public func isAuthorBlocked(_ author: String) -> Bool {
        let key = normalizedAuthor(author)
        guard !key.isEmpty else { return false }
        return storedBlockedAuthors.contains(key)
    }

    // MARK: - Reset

    /// Clears all moderation state: hidden reels and blocked authors.
    public func clearAll() {
        storedHiddenReelIDs = []
        storedBlockedAuthors = []
        notifyDidChange()
    }
}
