import CloudKit
import Foundation
import OSLog

public actor CloudKitSharingService {
    public static let shared = CloudKitSharingService()

    private static let containerIdentifier = "iCloud.es.everfolkstudio.ReelMind"
    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "CloudKitSharing")

    // Created lazily so pure record helpers (`makeOrganizationRecord` / `decodeOrganization`)
    // never require iCloud entitlements (e.g. in unit tests or unsigned builds).
    private lazy var container: CKContainer = CKContainer(identifier: Self.containerIdentifier)

    public init() {}

    // MARK: - Prepare Share

    public func prepareShare(for organization: Organization) async throws -> (share: CKShare, container: CKContainer) {
        // 1) Verifica el estatus de la cuenta
        let accountStatus = try await container.accountStatus()
        guard accountStatus == .available else {
            throw ReelMindError.cloudKitError(message: "iCloud account not available for sharing.")
        }

        // 2) Crea/asegura la zona CKRecordZone con nombre org_{organization.id}
        let zone = CKRecordZone(zoneName: "org_\(organization.id)")
        let database = container.privateCloudDatabase
        try? await database.modifyRecordZones(saving: [zone], deleting: [])

        // 3) Crea o recupera el registro raíz RMOrganization
        let rootRecordID = CKRecord.ID(recordName: "org_\(organization.id)", zoneID: zone.zoneID)
        let rootRecord = CKRecord(recordType: "RMOrganization", recordID: rootRecordID)
        rootRecord["name"] = organization.name as CKRecordValue
        rootRecord["payloadJSON"] = try? JSONEncoder().encode(OrganizationVaultRecord(from: organization)) as CKRecordValue
        rootRecord["updatedAt"] = Date() as CKRecordValue

        // 4) Crea CKShare con rootRecord, título y permisos privados
        let share = CKShare(rootRecord: rootRecord)
        share[CKShare.SystemFieldKey.title] = organization.name as CKRecordValue
        share.publicPermission = .none  // invitación privada por enlace de iCloud

        // 5) Sube los reels, folders y prompts locales de esa organization.id a esa zona
        let reels = await LocalVaultService.shared.loadReels()
        let folders = await LocalVaultService.shared.loadFolders()
        let prompts = await LocalVaultService.shared.loadPrompts()

        let orgReels = reels.filter { $0.orgId == organization.id }
        let orgFolders = folders.filter { $0.orgId == organization.id }
        let orgPrompts = prompts.filter { $0.orgId == organization.id }

        var allRecords: [CKRecord] = [rootRecord, share]

        // Sube reels a la zona
        for reel in orgReels {
            let reelRecordID = CKRecord.ID(recordName: "reel_\(reel.id)", zoneID: zone.zoneID)
            let reelRecord = CKRecord(recordType: "RMReel", recordID: reelRecordID)
            reelRecord["title"] = reel.title as CKRecordValue
            reelRecord["updatedAt"] = Date() as CKRecordValue
            if let data = try? JSONEncoder().encode(reel) {
                reelRecord["payloadJSON"] = data as CKRecordValue
            }
            allRecords.append(reelRecord)
        }

        // Sube folders a la zona
        for folder in orgFolders {
            let folderRecordID = CKRecord.ID(recordName: "folder_\(folder.id)", zoneID: zone.zoneID)
            let folderRecord = CKRecord(recordType: "RMFolder", recordID: folderRecordID)
            folderRecord["name"] = folder.name as CKRecordValue
            folderRecord["updatedAt"] = Date() as CKRecordValue
            if let data = try? JSONEncoder().encode(folder) {
                folderRecord["payloadJSON"] = data as CKRecordValue
            }
            allRecords.append(folderRecord)
        }

        // Sube prompts a la zona
        for prompt in orgPrompts {
            let promptRecordID = CKRecord.ID(recordName: "prompt_\(prompt.id)", zoneID: zone.zoneID)
            let promptRecord = CKRecord(recordType: "RMSavedPrompt", recordID: promptRecordID)
            promptRecord["title"] = prompt.title as CKRecordValue
            promptRecord["updatedAt"] = Date() as CKRecordValue
            if let data = try? JSONEncoder().encode(prompt) {
                promptRecord["payloadJSON"] = data as CKRecordValue
            }
            allRecords.append(promptRecord)
        }

        // 6) Guarda [rootRecord, share] y los registros adicionales con modifyRecords savePolicy .changedKeys
        let database2 = container.privateCloudDatabase
        try? await database2.modifyRecords(saving: allRecords, deleting: [], savePolicy: .changedKeys)

        // 7) Devuelve (share, container)
        return (share, container)
    }

    // MARK: - CloudKit Shared Database Subscriptions

    public func ensureSharedDatabaseSubscription() async {
        do {
            let subscription = CKDatabaseSubscription(subscriptionID: "reelmind-shared-db-changes")
            let notificationInfo = CKSubscription.NotificationInfo()
            notificationInfo.shouldSendContentAvailable = true
            subscription.notificationInfo = notificationInfo

            let sharedDatabase = container.sharedCloudDatabase
            _ = try await sharedDatabase.modifySubscriptions(saving: [subscription], deleting: [])

            logger.debug("Shared CloudKit subscription ensured: reelmind-shared-db-changes")
        } catch {
            // Ignore error if subscription already exists or iCloud not available
            logger.debug("CloudKit shared subscription note: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Accept Share

    public func acceptShare(metadata: CKShare.Metadata) async throws -> Organization? {
        // 1) Ensure shared database subscription for push notifications
        await ensureSharedDatabaseSubscription()

        // 2) Llama try await container.accept(metadata)
        _ = try await container.accept(metadata)

        // 2) Sincroniza esa zona desde container.sharedCloudDatabase
        //    recordZoneChanges(inZoneWith: metadata.share.recordID.zoneID, since: nil)
        let sharedDatabase = container.sharedCloudDatabase
        let zoneID = metadata.share.recordID.zoneID
        let changes = try await sharedDatabase.recordZoneChanges(inZoneWith: zoneID, since: nil)

        // 3) Decodifica RMOrganization, RMReel, RMFolder, RMSavedPrompt y los guarda en LocalVaultService.shared
        var organization: Organization?

        for (_, result) in changes.modificationResultsByID {
            guard case let .success(modification) = result else { continue }
            let record = modification.record

            switch record.recordType {
            case "RMOrganization":
                if let orgData = record["payloadJSON"] as? Data,
                   let decodedOrg = try? JSONDecoder().decode(OrganizationVaultRecord.self, from: orgData).toOrganization() {
                    organization = decodedOrg
                }
            case "RMReel":
                if let reelData = record["payloadJSON"] as? Data,
                   let decodedReel = try? JSONDecoder().decode(Reel.self, from: reelData) {
                    await LocalVaultService.shared.mergeRemoteReels([decodedReel])
                }
            case "RMFolder":
                if let folderData = record["payloadJSON"] as? Data,
                   let decodedFolder = try? JSONDecoder().decode(Folder.self, from: folderData) {
                    await LocalVaultService.shared.mergeRemoteFolders([decodedFolder])
                }
            case "RMSavedPrompt":
                if let promptData = record["payloadJSON"] as? Data,
                   let decodedPrompt = try? JSONDecoder().decode(SavedPrompt.self, from: promptData) {
                    await LocalVaultService.shared.mergeRemotePrompts([decodedPrompt])
                }
            default:
                break
            }
        }

        return organization
    }

    // MARK: - Sync Shared Zones

    public func syncSharedZones() async {
        // Ensure shared database subscription for push notifications
        await ensureSharedDatabaseSubscription()

        let sharedDatabase = container.sharedCloudDatabase
        do {
            let zones = try await sharedDatabase.allRecordZones()
            for zone in zones {
                let changes = try await sharedDatabase.recordZoneChanges(inZoneWith: zone.zoneID, since: nil)
                for (_, result) in changes.modificationResultsByID {
                    guard case let .success(modification) = result else { continue }
                    let record = modification.record

                    switch record.recordType {
                    case "RMOrganization":
                        if let orgData = record["payloadJSON"] as? Data,
                           let decodedOrg = try? JSONDecoder().decode(OrganizationVaultRecord.self, from: orgData).toOrganization() {
                            await LocalVaultService.shared.addOrUpdateOrganization(decodedOrg)
                        }
                    case "RMReel":
                        if let reelData = record["payloadJSON"] as? Data,
                           let decodedReel = try? JSONDecoder().decode(Reel.self, from: reelData) {
                            await LocalVaultService.shared.mergeRemoteReels([decodedReel])
                        }
                    case "RMFolder":
                        if let folderData = record["payloadJSON"] as? Data,
                           let decodedFolder = try? JSONDecoder().decode(Folder.self, from: folderData) {
                            await LocalVaultService.shared.mergeRemoteFolders([decodedFolder])
                        }
                    case "RMSavedPrompt":
                        if let promptData = record["payloadJSON"] as? Data,
                           let decodedPrompt = try? JSONDecoder().decode(SavedPrompt.self, from: promptData) {
                            await LocalVaultService.shared.mergeRemotePrompts([decodedPrompt])
                        }
                    default:
                        break
                    }
                }
            }
        } catch {
            logger.error("Failed to sync shared zones: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Helpers

    /// Helper no aislado para crear un CKRecord de organización desde un modelo Organization.
    /// - Parameters:
    ///   - org: The organization model to convert.
    ///   - zoneID: The CKRecordZone.ID where the record will be stored.
    /// - Returns: A CKRecord ready to be saved.
    nonisolated public func makeOrganizationRecord(from org: Organization, zoneID: CKRecordZone.ID) -> CKRecord {
        let recordID = CKRecord.ID(recordName: "org_\(org.id)", zoneID: zoneID)
        let record = CKRecord(recordType: "RMOrganization", recordID: recordID)
        record["name"] = org.name as CKRecordValue
        record["payloadJSON"] = try? JSONEncoder().encode(OrganizationVaultRecord(from: org)) as CKRecordValue
        record["updatedAt"] = Date() as CKRecordValue
        return record
    }

    /// Helper no aislado para decodificar un CKRecord a un modelo Organization?.
    /// - Parameter record: The CKRecord to decode.
    /// - Returns: An Organization? if successful, nil otherwise.
    nonisolated public func decodeOrganization(from record: CKRecord) -> Organization? {
        guard let orgData = record["payloadJSON"] as? Data,
              let vaultRecord = try? JSONDecoder().decode(OrganizationVaultRecord.self, from: orgData) else { return nil }
        return vaultRecord.toOrganization()
    }
}