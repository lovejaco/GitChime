import Foundation
import UserNotifications

@MainActor
public protocol SystemNotificationServiceProtocol: Sendable {
    func requestAuthorizationIfNeeded() async
    func deliverNewNotifications(_ notifications: [GitHubNotification]) async
    func setOpenHandler(_ handler: @escaping @MainActor @Sendable (URL, String?) -> Void)
}

@MainActor
public final class SystemNotificationService: NSObject, SystemNotificationServiceProtocol, UNUserNotificationCenterDelegate {
    private let isBundleSupported: Bool
    private var center: UNUserNotificationCenter? {
        isBundleSupported ? UNUserNotificationCenter.current() : nil
    }
    private var openHandler: (@MainActor @Sendable (URL, String?) -> Void)?
    private var hasRequestedAuthorization = false

    public override init() {
        self.isBundleSupported = Bundle.main.bundleIdentifier != nil
            && Bundle.main.bundleURL.pathExtension == "app"
        super.init()
        if let center {
            center.delegate = self
        }
    }

    public func setOpenHandler(_ handler: @escaping @MainActor @Sendable (URL, String?) -> Void) {
        self.openHandler = handler
    }

    public func requestAuthorizationIfNeeded() async {
        guard !hasRequestedAuthorization, let center else { return }
        hasRequestedAuthorization = true
        _ = try? await center.requestAuthorization(options: [.alert])
    }

    public func deliverNewNotifications(_ notifications: [GitHubNotification]) async {
        guard !notifications.isEmpty, let center else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        if notifications.count <= 3 {
            for notification in notifications {
                await postIndividualNotification(notification, using: center)
            }
        } else {
            for notification in notifications.prefix(2) {
                await postIndividualNotification(notification, using: center)
            }
            await postSummaryNotification(remainingCount: notifications.count - 2, using: center)
        }
    }

    private func postIndividualNotification(
        _ notification: GitHubNotification,
        using center: UNUserNotificationCenter
    ) async {
        let content = UNMutableNotificationContent()
        content.title = notification.repository.fullName
        content.subtitle = notification.notificationReason.displayLabel
        content.body = notification.subject.title
        content.sound = nil

        let resolvedURL = NotificationURLResolver.resolveURL(for: notification)
        content.userInfo = [
            "url": resolvedURL.absoluteString,
            "threadID": notification.id
        ]

        let request = UNNotificationRequest(
            identifier: "gitchime-\(notification.id)-\(Int(notification.updatedAt.timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }

    private func postSummaryNotification(
        remainingCount: Int,
        using center: UNUserNotificationCenter
    ) async {
        let content = UNMutableNotificationContent()
        content.title = "GitChime"
        content.body = "외 \(remainingCount)개의 새로운 GitHub 알림이 도착했습니다."
        content.sound = nil
        content.userInfo = [
            "url": "https://github.com/notifications"
        ]

        let request = UNNotificationRequest(
            identifier: "gitchime-summary-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let urlString = userInfo["url"] as? String
        let threadID = userInfo["threadID"] as? String

        if let urlString, let url = URL(string: urlString) {
            Task { @MainActor [weak self] in
                self?.openHandler?(url, threadID)
            }
        }
        completionHandler()
    }
}
