import Foundation

// MARK: - iCloud Sync & Push Notifications

extension SettingsViewModel {
    public func syncICloudNow() async {
        isSyncingICloud = true
        await CloudKitSyncService.shared.setSyncEnabled(iCloudSyncEnabled)
        let status = await CloudKitSyncService.shared.syncNow()
        iCloudSyncStatusText = status.displayText
        isSyncingICloud = false
    }

    public func refreshNotificationStatus() async {
        let service = NotificationService.shared
        self.notificationsEnabled = await service.isAuthorized()
    }

    public func requestNotificationPermission() async {
        let service = NotificationService.shared
        self.notificationsEnabled = await service.requestAuthorizationIfNeeded()
    }
}
