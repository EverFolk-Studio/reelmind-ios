import Foundation
import Security

/// Thread-safe service for secure storage of credentials in the iOS Keychain.
public final class KeychainService: Sendable {
    public static let shared = KeychainService()

    private let serviceName = "es.everfolkstudio.ReelMind"

    private init() {}

    // MARK: - Core Operations

    @discardableResult
    public func save(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        // First remove any existing item with this key
        delete(key: key)

        guard !value.isEmpty else { return true }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    public func get(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }

        return string
    }

    @discardableResult
    public func delete(key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key
        ]

        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: - Migration Helper

    /// Migrates a key from UserDefaults (standard or App Group) to Keychain if found, and clears it from UserDefaults.
    public func migrateFromUserDefaultsIfNeeded(key: String) {
        for defaults in [UserDefaults.standard, UserDefaults.appGroup] {
            if let userDefaultsValue = defaults.string(forKey: key),
               !userDefaultsValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                save(key: key, value: userDefaultsValue)
                defaults.removeObject(forKey: key)
            }
        }
    }
}

public extension UserDefaults {
    static let appGroupSuiteName = "group.es.everfolkstudio.ReelMind"

    /// Shared UserDefaults container accessible by both ReelMind and ReelMindShare.
    static var appGroup: UserDefaults {
        UserDefaults(suiteName: appGroupSuiteName) ?? .standard
    }

    /// Migrates shared configuration keys from `.standard` to `.appGroup` once.
    static func migrateSharedKeysIfNeeded() {
        let shared = appGroup
        guard shared !== UserDefaults.standard else { return }
        let keys = ["reelmind_use_server_mode", "reelmind_server_url", "gemini_model"]
        for key in keys {
            if shared.object(forKey: key) == nil, let legacy = UserDefaults.standard.object(forKey: key) {
                shared.set(legacy, forKey: key)
            }
        }
    }
}
