import Foundation
import UserNotifications

@MainActor
final class NotificationService {
    static let shared = NotificationService()
    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private init() {}

    func requestAuthorizationIfNeeded() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notifyDownloadStarted(name: String, zh: Bool) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = tr(zh, "Download Started", "开始下载")
        content.subtitle = name
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: "aria2flow-start-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func notifyDownloadCompleted(name: String, sizeText: String, zh: Bool) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = tr(zh, "Download Completed", "下载完成")
        content.subtitle = name
        content.body = sizeText
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "aria2flow-complete-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
