import CloudKit
import Foundation
import OSLog

public enum CloudKitSyncStatus: Sendable, Equatable {
    case disabled
    case syncing
    case synced(Date)
    case accountUnavailable
    case error(String)

    public var displayText: String {
        switch self {
        case .disabled:
            return "Desactivada"
        case .syncing:
            return "Sincronizando..."
        case let .synced(date):
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            return "Sincronizado (\(formatter.string(from: date)))"
        case .accountUnavailable:
            return "iCloud no disponible"
        case let .error(message):
            return "Error: \(message)"
        }
    }
}

public actor CloudKitSyncService {
    public static let shared = CloudKitSyncService()

    private static let enabledKey = "reelmind_icloud_sync_enabled"
    private static let changeTokenKey = "reelmind_icloud_zone_change_token"
    private static let containerIdentifier = "iCloud.es.everfolkstudio.ReelMind"
    private static let zoneName = "ReelMindVaultZone"

    private enum RecordType {
        static let reel = "RMReel"
        static let folder = "RMFolder"
        static let prompt = "RMSavedPrompt"
    }

    private let userDefaults: UserDefaults
    private let container: CKContainer
    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "CloudKitSync")
    private let zone = CKRecordZone(zoneName: zoneName)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public private(set) var syncStatus: CloudKitSyncStatus = .disabled
    private var syncEnabledFlag: Bool
    private var zoneCreated = false

    public init(userDefaults: UserDefaults = .appGroup) {
        self.userDefaults = userDefaults
        self.container = CKContainer(identifier: Self.containerIdentifier)

        if userDefaults.object(forKey: Self.enabledKey) != nil {
            self.syncEnabledFlag = userDefaults.bool(forKey: Self.enabledKey)
        } else {
            self.syncEnabledFlag = true
            userDefaults.set(true, forKey: Self.enabledKey)
        }
        self.syncStatus = self.syncEnabledFlag ? .disabled : .disabled
    }

    // MARK: - Enable / Disable

    public func isSyncEnabled() -> Bool {
        syncEnabledFlag
    }

    public func setSyncEnabled(_ enabled: Bool) {
        syncEnabledFlag = enabled
        userDefaults.set(enabled, forKey: Self.enabledKey)
        if !enabled {
            syncStatus = .disabled
        }
    }

    // MARK: - Full Incremental Sync

    public func syncNow() async -> CloudKitSyncStatus {
        guard syncEnabledFlag else {
            syncStatus = .disabled
            return .disabled
        }

        do {
            let status = try await container.accountStatus()
            guard status == .available else {
                syncStatus = .accountUnavailable
                return .accountUnavailable
            }

            // Ensure push notification subscription for private database changes
            await ensureDatabaseSubscription()

            syncStatus = .syncing
            let database = container.privateCloudDatabase
            try await ensureZoneExists(in: database)

            try await uploadLocalSnapshot(to: database)
            try await pullRemoteChanges(from: database)

            let now = Date()
            syncStatus = .synced(now)
            return .synced(now)
        } catch {
            logger.error("CloudKit sync failed: \(error.localizedDescription, privacy: .public)")
            let result = CloudKitSyncStatus.error(error.localizedDescription)
            syncStatus = result
            return result
        }
    }

    // MARK: - CloudKit Database Subscriptions

    public func ensureDatabaseSubscription() async {
        guard syncEnabledFlag else { return }
        do {
            let status = try await container.accountStatus()
            guard status == .available else { return }

            let subscription = CKDatabaseSubscription(subscriptionID: "reelmind-private-db-changes")
            let notificationInfo = CKSubscription.NotificationInfo()
            notificationInfo.shouldSendContentAvailable = true
            subscription.notificationInfo = notificationInfo

            let database = container.privateCloudDatabase
            _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])

            logger.debug("Private CloudKit subscription ensured: reelmind-private-db-changes")
        } catch {
            // Ignore error if subscription already exists or iCloud not available
            logger.debug("CloudKit subscription note: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Incremental Push Helpers

    public func pushUpsertReel(_ reel: Reel) async {
        await pushRecords([makeReelRecord(from: reel)])
    }

    public func pushDeleteReel(id: String) async {
        await deleteRecord(named: "reel_\(id)")
    }

    public func pushUpsertFolder(_ folder: Folder) async {
        await pushRecords([makeFolderRecord(from: folder)])
    }

    public func pushDeleteFolder(id: String) async {
        await deleteRecord(named: "folder_\(id)")
    }

    public func pushUpsertPrompt(_ prompt: SavedPrompt) async {
        await pushRecords([makePromptRecord(from: prompt)])
    }

    public func pushDeletePrompt(id: String) async {
        await deleteRecord(named: "prompt_\(id)")
    }

    // MARK: - Private CloudKit Operations

    private func ensureZoneExists(in database: CKDatabase) async throws {
        guard !zoneCreated else { return }
        _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
        zoneCreated = true
    }

    private func uploadLocalSnapshot(to database: CKDatabase) async throws {
        let local = LocalVaultService.shared
        let reels = await local.loadReels()
        let folders = await local.loadFolders()
        let prompts = await local.loadPrompts()

        var records: [CKRecord] = []
        records.reserveCapacity(reels.count + folders.count + prompts.count)
        records.append(contentsOf: reels.map(makeReelRecord(from:)))
        records.append(contentsOf: folders.map(makeFolderRecord(from:)))
        records.append(contentsOf: prompts.map(makePromptRecord(from:)))

        guard !records.isEmpty else { return }
        let chunkSize = 200
        for start in stride(from: 0, to: records.count, by: chunkSize) {
            let end = min(start + chunkSize, records.count)
            let batch = Array(records[start..<end])
            _ = try await database.modifyRecords(saving: batch, deleting: [], savePolicy: .changedKeys)
        }
    }

    private func pullRemoteChanges(from database: CKDatabase) async throws {
        var token = loadChangeToken()
        var fetchedReels: [Reel] = []
        var fetchedFolders: [Folder] = []
        var fetchedPrompts: [SavedPrompt] = []
        var deletedRecordNames: [String] = []

        var moreComing = true
        while moreComing {
            let changes = try await database.recordZoneChanges(inZoneWith: zone.zoneID, since: token)

            for (_, result) in changes.modificationResultsByID {
                guard case let .success(modification) = result else { continue }
                let record = modification.record
                switch record.recordType {
                case RecordType.reel:
                    if let reel = decodeModel(Reel.self, from: record) {
                        fetchedReels.append(reel)
                    }
                case RecordType.folder:
                    if let folder = decodeModel(Folder.self, from: record) {
                        fetchedFolders.append(folder)
                    }
                case RecordType.prompt:
                    if let prompt = decodeModel(SavedPrompt.self, from: record) {
                        fetchedPrompts.append(prompt)
                    }
                default:
                    break
                }
            }

            for deletion in changes.deletions {
                deletedRecordNames.append(deletion.recordID.recordName)
            }

            token = changes.changeToken
            moreComing = changes.moreComing
        }

        saveChangeToken(token)

        let local = LocalVaultService.shared
        if !fetchedReels.isEmpty { await local.mergeRemoteReels(fetchedReels) }
        if !fetchedFolders.isEmpty { await local.mergeRemoteFolders(fetchedFolders) }
        if !fetchedPrompts.isEmpty { await local.mergeRemotePrompts(fetchedPrompts) }

        for name in deletedRecordNames {
            if name.hasPrefix("reel_") {
                await local.deleteReel(id: String(name.dropFirst(5)))
            } else if name.hasPrefix("folder_") {
                await local.deleteFolder(id: String(name.dropFirst(7)))
            } else if name.hasPrefix("prompt_") {
                await local.deletePrompt(id: String(name.dropFirst(7)))
            }
        }
    }

    private func pushRecords(_ records: [CKRecord]) async {
        guard syncEnabledFlag, !records.isEmpty else { return }
        do {
            guard try await container.accountStatus() == .available else { return }
            let database = container.privateCloudDatabase
            try await ensureZoneExists(in: database)
            _ = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .changedKeys)
        } catch {
            logger.debug("Background CloudKit push skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func deleteRecord(named recordName: String) async {
        guard syncEnabledFlag else { return }
        do {
            guard try await container.accountStatus() == .available else { return }
            let database = container.privateCloudDatabase
            try await ensureZoneExists(in: database)
            let recordID = CKRecord.ID(recordName: recordName, zoneID: zone.zoneID)
            _ = try await database.modifyRecords(saving: [], deleting: [recordID])
        } catch {
            logger.debug("Background CloudKit delete skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - CKRecord Serialization

    nonisolated public func makeReelRecord(from reel: Reel) -> CKRecord {
        let recordID = CKRecord.ID(recordName: "reel_\(reel.id)", zoneID: CKRecordZone(zoneName: Self.zoneName).zoneID)
        let record = CKRecord(recordType: RecordType.reel, recordID: recordID)
        record["title"] = reel.title as CKRecordValue
        record["updatedAt"] = Date() as CKRecordValue
        if let data = try? JSONEncoder().encode(reel) {
            record["payloadJSON"] = data as CKRecordValue
        }
        return record
    }

    nonisolated public func makeFolderRecord(from folder: Folder) -> CKRecord {
        let recordID = CKRecord.ID(recordName: "folder_\(folder.id)", zoneID: CKRecordZone(zoneName: Self.zoneName).zoneID)
        let record = CKRecord(recordType: RecordType.folder, recordID: recordID)
        record["name"] = folder.name as CKRecordValue
        record["updatedAt"] = Date() as CKRecordValue
        if let data = try? JSONEncoder().encode(folder) {
            record["payloadJSON"] = data as CKRecordValue
        }
        return record
    }

    nonisolated public func makePromptRecord(from prompt: SavedPrompt) -> CKRecord {
        let recordID = CKRecord.ID(recordName: "prompt_\(prompt.id)", zoneID: CKRecordZone(zoneName: Self.zoneName).zoneID)
        let record = CKRecord(recordType: RecordType.prompt, recordID: recordID)
        record["title"] = prompt.title as CKRecordValue
        record["updatedAt"] = Date() as CKRecordValue
        if let data = try? JSONEncoder().encode(prompt) {
            record["payloadJSON"] = data as CKRecordValue
        }
        return record
    }

    nonisolated public func decodeModel<T: Decodable>(_ type: T.Type, from record: CKRecord) -> T? {
        guard let data = record["payloadJSON"] as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // MARK: - Full Purge

    /// Resets the local CloudKit change token and, when iCloud sync is enabled,
    /// deletes the private vault zone (which removes all synced records) and its
    /// database subscription. Best-effort: failures are logged and never block sign-out.
    public func purgeSyncState() async {
        saveChangeToken(nil)
        userDefaults.removeObject(forKey: Self.changeTokenKey)
        zoneCreated = false

        guard syncEnabledFlag else { return }
        do {
            guard try await container.accountStatus() == .available else { return }
            let database = container.privateCloudDatabase

            do {
                _ = try await database.modifyRecordZones(saving: [], deleting: [zone.zoneID])
            } catch {
                logger.debug("CloudKit zone purge note: \(error.localizedDescription, privacy: .public)")
            }

            do {
                _ = try await database.modifySubscriptions(saving: [], deleting: ["reelmind-private-db-changes"])
            } catch {
                logger.debug("CloudKit subscription purge note: \(error.localizedDescription, privacy: .public)")
            }
        } catch {
            logger.debug("CloudKit purge skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Change Token Persistence

    private func loadChangeToken() -> CKServerChangeToken? {
        guard let data = userDefaults.data(forKey: Self.changeTokenKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }

    private func saveChangeToken(_ token: CKServerChangeToken?) {
        guard let token else {
            userDefaults.removeObject(forKey: Self.changeTokenKey)
            return
        }
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) {
            userDefaults.set(data, forKey: Self.changeTokenKey)
        }
    }
}
