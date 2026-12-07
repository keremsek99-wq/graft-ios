import Foundation
import UserNotifications
import GraftKit

/// Local reminders for photo days (no push server). Rebuilt from the session list on every refresh.
enum Reminders {
    private static let prefix = "graft.shot."

    static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func schedule(_ sessions: [SessionRow]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            let today = LocalDate.today()
            for session in sessions where session.takenAt == nil {
                guard let due = LocalDate(iso: session.dueDate), due >= today else { continue }
                let content = UNMutableNotificationContent()
                content.title = String(localized: "Photo day")
                content.body = String(localized: "Today's progress photos take a minute. Same place, same light as last time.")
                content.sound = .default
                var when = DateComponents()
                when.year = due.year
                when.month = due.month
                when.day = due.day
                when.hour = 10
                let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
                center.add(UNNotificationRequest(identifier: prefix + session.id, content: content, trigger: trigger))
            }
        }
    }

    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
        }
    }
}
