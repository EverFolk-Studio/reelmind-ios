import CloudKit
import SwiftUI
import UserNotifications
import TipKit

// MARK: - App Delegate for CloudKit Share handling

@MainActor
final class ReelMindAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = ReelMindSceneDelegate.self
        return config
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        // Check if the notification is from CloudKit
        if CKNotification(fromRemoteNotificationDictionary: userInfo) != nil {
            // CloudKit push notification received
            Task {
                await CloudKitSyncService.shared.syncNow()
                await CloudKitSharingService.shared.syncSharedZones()
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: NSNotification.Name("ReelMindCloudKitShareAccepted"),
                        object: nil
                    )
                }
                completionHandler(.newData)
            }
        } else {
            // Not a CloudKit notification
            completionHandler(.noData)
        }
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        Task {
            _ = try? await CloudKitSharingService.shared.acceptShare(metadata: cloudKitShareMetadata)
            await MainActor.run {
                NotificationCenter.default.post(
                    name: NSNotification.Name("ReelMindCloudKitShareAccepted"),
                    object: nil
                )
            }
        }
    }
}

@MainActor
final class ReelMindSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        Task {
            _ = try? await CloudKitSharingService.shared.acceptShare(metadata: cloudKitShareMetadata)
            await MainActor.run {
                NotificationCenter.default.post(
                    name: NSNotification.Name("ReelMindCloudKitShareAccepted"),
                    object: nil
                )
            }
        }
    }
}

@main
struct ReelMindApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var lockService = AppLockService.shared

    // Register the app delegate for CloudKit share acceptance
    @UIApplicationDelegateAdaptor(ReelMindAppDelegate.self) var appDelegate

    init() {
        CrashDiagnosticsService.shared.start()
        try? Tips.configure([
            .displayFrequency(.immediate),
            .datastoreLocation(.applicationDefault)
        ])
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView()

                if lockService.isLocked {
                    AppLockView()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: lockService.isLocked)
            .onAppear {
                lockService.isAppActive = (scenePhase == .active)
            }
            .onChange(of: scenePhase) { _, newPhase in
                lockService.isAppActive = (newPhase == .active)
                if newPhase == .background || newPhase == .inactive {
                    lockService.lock()
                }
                if newPhase == .background {
                    // Silent, non-blocking rotating local snapshot; skipped when empty or recent.
                    Task.detached(priority: .utility) {
                        _ = await LocalVaultService.shared.createAutoBackupIfNeeded()
                    }
                }
            }
        }
    }
}
