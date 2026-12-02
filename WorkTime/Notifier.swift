import Foundation
import UserNotifications

/// 本機通知：自動打卡結果、上班／下班／加班提醒
enum Notifier {
    static let endOfDayID = "endOfDay"

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 一則排定好的提醒
    struct Planned {
        var id: String
        var date: Date
        var title: String
        var body: String
    }

    private static let prefix = "wt."

    /// 取消先前排定的提醒，改排這一批（自動打卡的即時通知不受影響）
    static func reschedule(_ list: [Planned]) {
        let center = UNUserNotificationCenter.current()
        // 舊版只用 "endOfDay" 這個 ID
        center.removePendingNotificationRequests(withIdentifiers: [endOfDayID])
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for p in list where p.date.timeIntervalSinceNow > 1 {
                let content = UNMutableNotificationContent()
                content.title = p.title
                content.body = p.body
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: p.date.timeIntervalSinceNow, repeats: false)
                center.add(UNNotificationRequest(identifier: prefix + p.id, content: content, trigger: trigger))
            }
        }
    }
}
