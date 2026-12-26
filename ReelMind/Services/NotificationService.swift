import Foundation
import UserNotifications
import OSLog

public final class NotificationService: Sendable {
    public static let shared = NotificationService()

    private let logger = Logger(subsystem: "es.everfolkstudio.ReelMind", category: "NotificationService")

    private init() {}

    // MARK: - Authorization

    public func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus != .authorized {
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                logger.error("Failed to request notification authorization: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        return true
    }

    public func isAuthorized() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        return settings.authorizationStatus == .authorized
    }

    // MARK: - Local Notification

    public func scheduleLocalNotification(title: String, body: String, identifier: String = UUID().uuidString) async {
        guard await isAuthorized() else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        // Use nil trigger for immediate local notification
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)

        do {
            try await UNUserNotificationCenter.current().add(request)
            logger.debug("Local notification scheduled: \(title, privacy: .public)")
        } catch {
            logger.error("Failed to schedule local notification: \(error.localizedDescription, privacy: .public)")
        }
    }
}