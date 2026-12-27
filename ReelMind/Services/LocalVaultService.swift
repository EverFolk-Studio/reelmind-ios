import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

#if canImport(WidgetKit)

#endif

public struct OrganizationVaultRecord: Codable, Sendable {
    public let id: String
    public let name: String
    public let slug: String
    public let description: String
    public let ownerId: String
    public let ownerUsername: String?
    public let role: String?
    public let membersCount: Int
    public let reelsCount: Int
    public let createdAt: String
    public let updatedAt: String
    public let logoData: String?

    public init(from organization: Organization) {
        self.id = organization.id
        self.name = organization.name
        self.slug = organization.slug
        self.description = organization.description
        self.ownerId = organization.ownerId
        self.ownerUsername = organization.ownerUsername
        self.role = organization.role
        self.membersCount = organization.membersCount
        self.reelsCount = organization.reelsCount
        self.createdAt = organization.createdAt
        self.updatedAt = organization.updatedAt
        self.logoData = organization.logoData
    }

    public func toOrganization() -> Organization {
        Organization(
            id: id,
            name: name,
            slug: slug,
            description: description,
            ownerId: ownerId,
            ownerUsername: ownerUsername,
            role: role,
            membersCount: membersCount,
            reelsCount: reelsCount,
            createdAt: createdAt,
            updatedAt: updatedAt,
            logoData: logoData
        )
    }
}

public actor LocalVaultService {
    public static let shared = LocalVaultService()

    private var cachedReels: [Reel]?
    private var cachedReelsModDate: Date?
    private var cachedFolders: [Folder]?
    private var cachedFoldersModDate: Date?
    private var cachedPrompts: [SavedPrompt]?
    private var cachedPromptsModDate: Date?

    private let storageDirectoryOverride: URL?
    private let nowProvider: @Sendable () -> Date

    private var fileManager: FileManager {
        FileManager.default
    }

    private init() {
        self.storageDirectoryOverride = nil
        self.nowProvider = { Date() }
        Self.createStorageIfNeeded()
    }

    /// Injectable initializer used by tests and isolated stores.
    init(storageDirectory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.storageDirectoryOverride = storageDirectory
        self.nowProvider = now
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: storageDirectory.path) {
            try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }
    }

    private static let appGroupIdentifier = "group.es.everfolkstudio.ReelMind"

    private static var storageDirectory: URL {
        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return containerURL.appendingPathComponent("ReelMind", isDirectory: true)
        }
        let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ReelMind", isDirectory: true)
    }

    private static var legacyStorageDirectory: URL {
        let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ReelMind", isDirectory: true)
    }

    private var storageDirectory: URL {
        storageDirectoryOverride ?? Self.storageDirectory
    }

    private func ensureStorageDirectory() {
        if storageDirectoryOverride == nil {
            Self.createStorageIfNeeded()
        } else if !fileManager.fileExists(atPath: storageDirectory.path) {
            try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }
    }

    private var reelsFileURL: URL {
        storageDirectory.appendingPathComponent("reels_vault.json")
    }

    private var foldersFileURL: URL {
        storageDirectory.appendingPathComponent("folders_vault.json")
    }

    private var promptsFileURL: URL {
        storageDirectory.appendingPathComponent("saved_prompts_vault.json")
    }

    private var organizationsFileURL: URL {
        storageDirectory.appendingPathComponent("organizations_vault.json")
    }

    private static func createStorageIfNeeded() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: storageDirectory.path) {
            try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        }

        // Migrate from legacy app support directory if moving to App Group container
        if storageDirectory.path != legacyStorageDirectory.path {
            let legacyReels = legacyStorageDirectory.appendingPathComponent("reels_vault.json")
            let targetReels = storageDirectory.appendingPathComponent("reels_vault.json")
            if fileManager.fileExists(atPath: legacyReels.path) && !fileManager.fileExists(atPath: targetReels.path) {
                try? fileManager.copyItem(at: legacyReels, to: targetReels)
            }

            let legacyFolders = legacyStorageDirectory.appendingPathComponent("folders_vault.json")
            let targetFolders = storageDirectory.appendingPathComponent("folders_vault.json")
            if fileManager.fileExists(atPath: legacyFolders.path) && !fileManager.fileExists(atPath: targetFolders.path) {
                try? fileManager.copyItem(at: legacyFolders, to: targetFolders)
            }
        }
    }

    // MARK: - Reels Operations

    private func fileModificationDate(for url: URL) -> Date? {
        (try? fileManager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    public func loadReels() -> [Reel] {
        ensureStorageDirectory()
        let diskModDate = fileModificationDate(for: reelsFileURL)
        if let cached = cachedReels, let diskModDate, diskModDate == cachedReelsModDate {
            return cached
        }

        guard fileManager.fileExists(atPath: reelsFileURL.path) else {
            let samples = SampleData.initialReels
            saveReels(samples)
            return samples
        }

        do {
            let data = try Data(contentsOf: reelsFileURL)
            let loaded = try JSONDecoder().decode([Reel].self, from: data)
            self.cachedReels = loaded
            self.cachedReelsModDate = diskModDate
            return loaded
        } catch {
            return []
        }
    }

    public func saveReels(_ reels: [Reel]) {
        self.cachedReels = reels
        ensureStorageDirectory()
        do {
            let data = try JSONEncoder().encode(reels)
            try data.write(to: reelsFileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            self.cachedReelsModDate = fileModificationDate(for: reelsFileURL)
            #if canImport(WidgetKit)
            
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        } catch {
            SecurityAuditLogger.shared.log(event: "Failed to persist local reels vault.", severity: .warning)
        }
    }

    public func addOrUpdateReel(_ reel: Reel) {
        var existing = loadReels()
        if let index = existing.firstIndex(where: { $0.id == reel.id }) {
            existing[index] = reel
        } else {
            existing.insert(reel, at: 0)
        }
        saveReels(existing)
    }

    public func deleteReel(id: String) {
        var existing = loadReels()
        existing.removeAll { $0.id == id }
        saveReels(existing)
    }

    // MARK: - Export and Restore

    public func exportVaultAsMarkdown() -> String {
        let reels = loadReels()
        var markdown = "# ReelMind AI Vault Export\n\n"
        markdown += "Exported on: \(ISO8601DateFormatter().string(from: Date()))\n"
        markdown += "Total Saved Reels: \(reels.count)\n\n---\n\n"

        for reel in reels {
            markdown += "## \(reel.title)\n"
            markdown += "- **Platform:** \(reel.platform.capitalized)\n"
            if !reel.difficulty.isEmpty {
                markdown += "- **Difficulty:** \(reel.difficulty)\n"
            }
            if let time = reel.estimatedTime, !time.isEmpty {
                markdown += "- **Estimated Time:** \(time)\n"
            }
            markdown += "- **URL:** \(reel.url)\n\n"
            markdown += "### Summary\n\(reel.summary)\n\n"

            if !reel.aiTools.isEmpty {
                markdown += "### Mentioned AI Tools\n" + reel.aiTools.map { "- \($0)" }.joined(separator: "\n") + "\n\n"
            }

            if !reel.keySteps.isEmpty {
                markdown += "### Step-by-Step Guide\n" + reel.keySteps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") + "\n\n"
            }

            if !reel.prompts.isEmpty {
                markdown += "### Prompts & Formulas\n" + reel.prompts.map { "```\n\($0)\n```" }.joined(separator: "\n\n") + "\n\n"
            }

            if !reel.userNotes.isEmpty {
                markdown += "### Personal Notes\n\(reel.userNotes)\n\n"
            }

            markdown += "---\n\n"
        }
        return markdown
    }

    // MARK: - Full JSON Backup & Restore

    /// Non-secret settings persisted in JSON backups.
    ///
    /// `geminiApiKey` and `apiToken` are kept as decode-only properties for
    /// backwards compatibility with older backups, but they are never encoded
    /// and are discarded on import so credentials only live in the Keychain.
    public struct BackupSettings: Codable, Sendable {
        public let useServerMode: Bool
        public let serverURL: String
        public let geminiModel: String
        public let biometricEnabled: Bool
        public let geminiApiKey: String?
        public let apiToken: String?

        private enum CodingKeys: String, CodingKey {
            case useServerMode
            case serverURL
            case geminiModel
            case biometricEnabled
            case geminiApiKey
            case apiToken
        }

        public init(
            useServerMode: Bool,
            serverURL: String,
            geminiModel: String,
            biometricEnabled: Bool,
            geminiApiKey: String? = nil,
            apiToken: String? = nil
        ) {
            self.useServerMode = useServerMode
            self.serverURL = serverURL
            self.geminiModel = geminiModel
            self.biometricEnabled = biometricEnabled
            self.geminiApiKey = geminiApiKey
            self.apiToken = apiToken
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.useServerMode = try container.decodeIfPresent(Bool.self, forKey: .useServerMode) ?? false
            self.serverURL = try container.decodeIfPresent(String.self, forKey: .serverURL) ?? ""
            self.geminiModel = try container.decodeIfPresent(String.self, forKey: .geminiModel) ?? "gemini-3.5-flash-lite"
            self.biometricEnabled = try container.decodeIfPresent(Bool.self, forKey: .biometricEnabled) ?? false
            // Secrets are intentionally ignored when restoring a backup.
            self.geminiApiKey = nil
            self.apiToken = nil
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(useServerMode, forKey: .useServerMode)
            try container.encode(serverURL, forKey: .serverURL)
            try container.encode(geminiModel, forKey: .geminiModel)
            try container.encode(biometricEnabled, forKey: .biometricEnabled)
            // Never export `geminiApiKey` or `apiToken` in plaintext.
        }

        /// Returns a copy guaranteed to carry no credential material.
        public func sanitizedForExport() -> BackupSettings {
            BackupSettings(
                useServerMode: useServerMode,
                serverURL: serverURL,
                geminiModel: geminiModel,
                biometricEnabled: biometricEnabled,
                geminiApiKey: nil,
                apiToken: nil
            )
        }
    }

    public struct ReelMindBackup: Codable, Sendable {
        public let version: Int
        public let exportedAt: String
        public let reels: [Reel]
        public let folders: [Folder]
        public let prompts: [SavedPrompt]
        public let settings: BackupSettings
    }

    public func exportFullBackupData(settings: BackupSettings) throws -> Data {
        let backup = ReelMindBackup(
            version: 1,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            reels: loadReels(),
            folders: loadFolders(),
            prompts: loadPrompts(),
            settings: settings.sanitizedForExport()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    public func importFullBackupData(_ data: Data) throws -> ReelMindBackup {
        let backup = try JSONDecoder().decode(ReelMindBackup.self, from: data)
        applyBackup(backup)
        return backup
    }

    private func applyBackup(_ backup: ReelMindBackup) {
        saveReels(backup.reels)
        saveFolders(backup.folders)
        savePrompts(backup.prompts)
    }

    // MARK: - Automatic Rotating Local Backups

    private static let autoBackupDirectoryName = "AutoBackups"
    private static let autoBackupFilePrefix = "auto_backup_"

    private var autoBackupsDirectory: URL {
        storageDirectory.appendingPathComponent(Self.autoBackupDirectoryName, isDirectory: true)
    }

    private func autoBackupTimestamp(for date: Date) -> String {
        let millis = Int64((date.timeIntervalSince1970 * 1000).rounded())
        return String(format: "%013lld", millis)
    }

    private func backupDate(for url: URL) -> Date? {
        let name = url.deletingPathExtension().lastPathComponent
        if name.hasPrefix(Self.autoBackupFilePrefix) {
            let rawTimestamp = String(name.dropFirst(Self.autoBackupFilePrefix.count))
            if let millis = Int64(rawTimestamp) {
                return Date(timeIntervalSince1970: Double(millis) / 1000)
            }
        }
        return fileModificationDate(for: url)
    }

    /// Returns automatic backups newest-first.
    public func listAutoBackups() -> [URL] {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: autoBackupsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return entries
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix(Self.autoBackupFilePrefix) && name.hasSuffix(".json")
            }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public func latestAutoBackupDate() -> Date? {
        guard let latest = listAutoBackups().first else { return nil }
        return backupDate(for: latest)
    }

    private func hasNonEmptyArray<T: Decodable>(of type: T.Type, at url: URL) -> Bool {
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([T].self, from: data) else {
            return false
        }
        return !items.isEmpty
    }

    private func vaultContainsData() -> Bool {
        hasNonEmptyArray(of: Reel.self, at: reelsFileURL)
            || hasNonEmptyArray(of: Folder.self, at: foldersFileURL)
            || hasNonEmptyArray(of: SavedPrompt.self, at: promptsFileURL)
            || hasNonEmptyArray(of: OrganizationVaultRecord.self, at: organizationsFileURL)
    }

    private func currentBackupSettings() -> BackupSettings {
        let defaults = UserDefaults.appGroup
        return BackupSettings(
            useServerMode: defaults.bool(forKey: "reelmind_use_server_mode"),
            serverURL: defaults.string(forKey: "reelmind_server_url") ?? "",
            geminiModel: defaults.string(forKey: "gemini_model") ?? "gemini-3.5-flash-lite",
            biometricEnabled: UserDefaults.standard.bool(forKey: "biometric_lock_enabled"),
            geminiApiKey: nil,
            apiToken: nil
        )
    }

    /// Creates a sanitized JSON snapshot in `AutoBackups/` when the vault has data,
    /// the newest snapshot is older than `minInterval`, and rotates old snapshots
    /// keeping only the newest `maxKeep` files. Returns the created file URL, or
    /// `nil` when the backup was skipped or could not be written.
    @discardableResult
    public func createAutoBackupIfNeeded(
        minInterval: TimeInterval = 12 * 60 * 60,
        maxKeep: Int = 3,
        settings: BackupSettings? = nil,
        now: Date? = nil
    ) -> URL? {
        ensureStorageDirectory()
        guard vaultContainsData() else { return nil }

        let referenceDate = now ?? nowProvider()
        if let newest = listAutoBackups().first,
           let newestDate = backupDate(for: newest),
           referenceDate.timeIntervalSince(newestDate) < minInterval {
            return nil
        }

        let effectiveSettings = (settings ?? currentBackupSettings()).sanitizedForExport()
        do {
            let data = try exportFullBackupData(settings: effectiveSettings)
            if !fileManager.fileExists(atPath: autoBackupsDirectory.path) {
                try fileManager.createDirectory(at: autoBackupsDirectory, withIntermediateDirectories: true)
            }
            let filename = "\(Self.autoBackupFilePrefix)\(autoBackupTimestamp(for: referenceDate)).json"
            let destination = autoBackupsDirectory.appendingPathComponent(filename)
            try data.write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])

            let keepCount = max(1, maxKeep)
            for staleURL in listAutoBackups().dropFirst(keepCount) {
                try? fileManager.removeItem(at: staleURL)
            }
            return fileManager.fileExists(atPath: destination.path) ? destination : nil
        } catch {
            SecurityAuditLogger.shared.log(
                event: "Failed to create automatic local backup: \(error.localizedDescription)",
                severity: .warning
            )
            return nil
        }
    }

    @discardableResult
    public func restoreLatestAutoBackup() throws -> ReelMindBackup {
        guard let latest = listAutoBackups().first else {
            throw ReelMindError.serverError(message: "No hay copias automáticas disponibles.")
        }
        let data = try Data(contentsOf: latest)
        let backup = try JSONDecoder().decode(ReelMindBackup.self, from: data)
        applyBackup(backup)
        return backup
    }

    /// Clears every locally persisted vault store (reels, folders, prompts and organizations).
    /// Empty arrays are written instead of deleting files so `loadReels()` does not reseed sample data.
    public func purgeAllData() {
        ensureStorageDirectory()
        saveReels([])
        saveFolders([])
        savePrompts([])
        saveOrganizations([])

        // Remove any stale legacy copies stored outside the App Group container.
        if storageDirectoryOverride == nil, storageDirectory.path != Self.legacyStorageDirectory.path {
            for filename in ["reels_vault.json", "folders_vault.json", "saved_prompts_vault.json", "organizations_vault.json"] {
                try? fileManager.removeItem(at: Self.legacyStorageDirectory.appendingPathComponent(filename))
            }
        }

        // Automatic backups must not survive a full data purge.
        try? fileManager.removeItem(at: autoBackupsDirectory)
    }

    public func restoreSampleReels() {
        let samples = SampleData.initialReels
        saveReels(samples)
    }

    // MARK: - Folders Operations

    public func loadFolders() -> [Folder] {
        ensureStorageDirectory()
        let diskModDate = fileModificationDate(for: foldersFileURL)
        if let cached = cachedFolders, let diskModDate, diskModDate == cachedFoldersModDate {
            return cached
        }

        guard fileManager.fileExists(atPath: foldersFileURL.path) else {
            let samples = SampleData.initialFolders
            saveFolders(samples)
            return samples
        }

        do {
            let data = try Data(contentsOf: foldersFileURL)
            let loaded = try JSONDecoder().decode([Folder].self, from: data)
            self.cachedFolders = loaded
            self.cachedFoldersModDate = diskModDate
            return loaded
        } catch {
            return []
        }
    }

    public func saveFolders(_ folders: [Folder]) {
        self.cachedFolders = folders
        ensureStorageDirectory()
        do {
            let data = try JSONEncoder().encode(folders)
            try data.write(to: foldersFileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            self.cachedFoldersModDate = fileModificationDate(for: foldersFileURL)
        } catch {
            SecurityAuditLogger.shared.log(event: "Failed to persist local folders vault.", severity: .warning)
        }
    }

    public func addFolder(_ folder: Folder) {
        var existing = loadFolders()
        existing.append(folder)
        saveFolders(existing)
    }

    public func renameFolder(id: String, name: String) {
        var folders = loadFolders()
        if let idx = folders.firstIndex(where: { $0.id == id }) {
            folders[idx].name = name
            saveFolders(folders)
        }
        var reels = loadReels()
        var changed = false
        for i in reels.indices where reels[i].folderId == id {
            reels[i].folderName = name
            changed = true
        }
        if changed { saveReels(reels) }
    }

    public func deleteFolder(id: String) {
        var folders = loadFolders()
        folders.removeAll { $0.id == id }
        saveFolders(folders)

        var reels = loadReels()
        var changed = false
        for i in reels.indices where reels[i].folderId == id {
            reels[i].folderId = nil
            reels[i].folderName = nil
            changed = true
        }
        if changed { saveReels(reels) }
    }

    // MARK: - Saved Prompts Operations

    public func loadPrompts() -> [SavedPrompt] {
        ensureStorageDirectory()
        let diskModDate = fileModificationDate(for: promptsFileURL)
        if let cached = cachedPrompts, let diskModDate, diskModDate == cachedPromptsModDate {
            return cached
        }

        guard fileManager.fileExists(atPath: promptsFileURL.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: promptsFileURL)
            let loaded = try JSONDecoder().decode([SavedPrompt].self, from: data)
            self.cachedPrompts = loaded
            self.cachedPromptsModDate = diskModDate
            return loaded
        } catch {
            return []
        }
    }

    public func savePrompts(_ prompts: [SavedPrompt]) {
        self.cachedPrompts = prompts
        ensureStorageDirectory()
        do {
            let data = try JSONEncoder().encode(prompts)
            try data.write(to: promptsFileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            self.cachedPromptsModDate = fileModificationDate(for: promptsFileURL)
            #if canImport(WidgetKit)
            
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        } catch {
            SecurityAuditLogger.shared.log(event: "Failed to persist saved prompts vault.", severity: .warning)
        }
    }

    public func addOrUpdatePrompt(_ prompt: SavedPrompt) {
        var existing = loadPrompts()
        if let index = existing.firstIndex(where: { $0.id == prompt.id }) {
            existing[index] = prompt
        } else {
            existing.insert(prompt, at: 0)
        }
        savePrompts(existing)
    }

    public func deletePrompt(id: String) {
        var existing = loadPrompts()
        existing.removeAll { $0.id == id }
        savePrompts(existing)
    }

    // MARK: - Organization Operations

    public func loadOrganizations() -> [Organization] {
        ensureStorageDirectory()
        let diskModDate = fileModificationDate(for: organizationsFileURL)
        if let cached = cachedOrganizations, let diskModDate, diskModDate == cachedOrganizationsModDate {
            return cached
        }

        guard fileManager.fileExists(atPath: organizationsFileURL.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: organizationsFileURL)
            let loaded = try JSONDecoder().decode([OrganizationVaultRecord].self, from: data)
                .map { $0.toOrganization() }
            self.cachedOrganizations = loaded
            self.cachedOrganizationsModDate = diskModDate
            return loaded
        } catch {
            SecurityAuditLogger.shared.log(event: "Failed to load organizations vault: \(error.localizedDescription)", severity: .warning)
            return []
        }
    }

    private var cachedOrganizations: [Organization]?
    private var cachedOrganizationsModDate: Date?

    public func saveOrganizations(_ orgs: [Organization]) {
        self.cachedOrganizations = orgs
        ensureStorageDirectory()
        do {
            let records = orgs.map { OrganizationVaultRecord(from: $0) }
            let data = try JSONEncoder().encode(records)
            try data.write(to: organizationsFileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            self.cachedOrganizationsModDate = fileModificationDate(for: organizationsFileURL)
        } catch {
            SecurityAuditLogger.shared.log(event: "Failed to persist organizations vault: \(error.localizedDescription)", severity: .warning)
        }
    }

    public func addOrUpdateOrganization(_ org: Organization) {
        var existing = loadOrganizations()
        if let index = existing.firstIndex(where: { $0.id == org.id }) {
            existing[index] = org
        } else {
            existing.append(org)
        }
        saveOrganizations(existing)
    }

    public func deleteOrganization(id: String) {
        var existing = loadOrganizations()
        existing.removeAll { $0.id == id }
        saveOrganizations(existing)
    }

    // MARK: - Remote Merge Methods (for CloudKit sync)

    /// Fusiona un arreglo de `Reel` remotos, evitando duplicados por `id` en O(n + m).
    public func mergeRemoteReels(_ reels: [Reel]) {
        var existing = loadReels()
        var existingIds = Set(existing.map(\.id))
        existingIds.reserveCapacity(existingIds.count + reels.count)
        for reel in reels where existingIds.insert(reel.id).inserted {
            existing.append(reel)
        }
        saveReels(existing)
    }

    /// Fusiona un arreglo de `Folder` remotos, evitando duplicados por `id` en O(n + m).
    public func mergeRemoteFolders(_ folders: [Folder]) {
        var existing = loadFolders()
        var existingIds = Set(existing.map(\.id))
        existingIds.reserveCapacity(existingIds.count + folders.count)
        for folder in folders where existingIds.insert(folder.id).inserted {
            existing.append(folder)
        }
        saveFolders(existing)
    }

    /// Fusiona un arreglo de `SavedPrompt` remotos, evitando duplicados por `id` en O(n + m).
    public func mergeRemotePrompts(_ prompts: [SavedPrompt]) {
        var existing = loadPrompts()
        var existingIds = Set(existing.map(\.id))
        existingIds.reserveCapacity(existingIds.count + prompts.count)
        for prompt in prompts where existingIds.insert(prompt.id).inserted {
            existing.append(prompt)
        }
        savePrompts(existing)
    }

    /// Fusiona un solo `Organization` remoto, persistiendo localmente en el vault.
    public func mergeRemoteOrganization(_ organization: Organization) {
        addOrUpdateOrganization(organization)
    }
}

// MARK: - App Store Quality Sample Data

public enum SampleData {
    public static var initialFolders: [Folder] {
        [
            Folder(id: "ai-video", name: "AI Video & 3D", icon: "🎬", color: "#8b5cf6", totalReelCount: 1),
            Folder(id: "prompt-eng", name: "Prompt Vault", icon: "⚡", color: "#ec4899", totalReelCount: 1),
            Folder(id: "dev-tools", name: "Dev & Agents", icon: "💻", color: "#3b82f6", totalReelCount: 1)
        ]
    }

    public static var initialReels: [Reel] {
        [
            Reel(
                id: "sample-1",
                url: "https://www.instagram.com/reel/sample1/",
                platform: "Instagram",
                author: "ai_creator",
                title: "Midjourney v6.1 Ultra-Realistic Lighting Formula",
                summary: "Master cinematic lighting and photorealism in Midjourney with precise focal length and dynamic ISO modifiers.",
                aiTools: ["Midjourney v6.1", "Magnific AI"],
                keySteps: [
                    "Specify lens aperture (e.g. 85mm f/1.4 lens) for depth of field.",
                    "Add volumetric cinematic rim lighting in the background.",
                    "Apply --stylize 250 --v 6.1 parameter flags."
                ],
                prompts: [
                    "/imagine prompt: extreme close-up portrait of an astronaut with reflective gold visor, mars desert reflection, 85mm f/1.4 lens, natural sunlight, cinematic rim lighting, 8k resolution, raw photo --ar 16:9 --v 6.1 --style raw"
                ],
                tags: ["midjourney", "prompt", "lighting", "photography"],
                difficulty: "Principiante",
                estimatedTime: "< 5 min",
                status: "favorite",
                userNotes: "Probar este fin de semana para miniaturas de YouTube.",
                folderId: "prompt-eng",
                folderName: "Prompt Vault",
                mediaType: "reel",
                createdAt: "2026-11-23T12:00:00Z",
                updatedAt: "2026-11-23T12:00:00Z"
            ),
            Reel(
                id: "sample-2",
                url: "https://www.tiktok.com/@techguru/sample2",
                platform: "TikTok",
                author: "techguru",
                title: "Claude Code CLI: Full Agentic Coding Setup",
                summary: "Automate terminal tasks, code migrations, and debugging using Anthropic Claude Code command-line agent.",
                aiTools: ["Claude Code", "Cursor", "Terminal"],
                keySteps: [
                    "Install Claude Code via npm global package.",
                    "Initialize project context with claude config.",
                    "Use prompt chaining to generate modular Swift/Node code."
                ],
                prompts: [
                    "claude --prompt 'Refactor this module into clean MVVM architecture with Swift Concurrency'"
                ],
                tags: ["claude", "agents", "coding", "cli"],
                difficulty: "Intermedio",
                estimatedTime: "15-30 min",
                status: "tested",
                userNotes: "Totalmente compatible con nuestro workflow en Mac.",
                folderId: "dev-tools",
                folderName: "Dev & Agents",
                mediaType: "reel",
                createdAt: "2026-11-23T12:15:00Z",
                updatedAt: "2026-11-23T12:15:00Z"
            )
        ]
    }
}
