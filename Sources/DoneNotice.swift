import AppKit
import UserNotifications

/// A Mac notification for a finished AI task. Off unless switched on in the menu: the tree already shows it. Made on this Mac; nothing is sent anywhere.
final class DoneNotice: NSObject, UNUserNotificationCenterDelegate {
    private static let onKey = "doneNoticeOn"
    private let center = UNUserNotificationCenter.current()
    /// the notification was clicked
    var onClick: (() -> Void)?

    var isOn: Bool { UserDefaults.standard.bool(forKey: Self.onKey) }

    override init() {
        super.init()
        center.delegate = self
        if isOn { askPermission() }
    }

    func toggle() {
        UserDefaults.standard.set(!isOn, forKey: Self.onKey)
        guard isOn else { return center.removeAllDeliveredNotifications() }
        askPermission { allowed in
            // refused earlier: the system does not ask twice, so show where to allow it
            let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"
            if !allowed, let url = URL(string: page) { NSWorkspace.shared.open(url) }
        }
    }

    func post() {
        guard isOn else { return }
        let content = UNMutableNotificationContent()
        content.title = text("AI 작업이 끝났어요 🌸", "Your AI task is done 🌸")
        // one identifier: a new notice replaces the last one instead of piling up
        center.add(UNNotificationRequest(identifier: "done", content: content, trigger: nil)) { error in
            if let error { NSLog("notice: \(error.localizedDescription)") }
        }
    }

    private func askPermission(then answer: ((Bool) -> Void)? = nil) {
        center.requestAuthorization(options: [.alert]) { allowed, error in
            NSLog("notice permission: \(allowed) \(error?.localizedDescription ?? "")")
            DispatchQueue.main.async { answer?(allowed) }
        }
    }

    /// without this, nothing is shown while the app itself is active
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void) {
        show([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler finish: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier { DispatchQueue.main.async { self.onClick?() } }
        finish()
    }
}
