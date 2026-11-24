import Foundation
import UserNotifications

/// Optional gentle daily reminder to practice (spec: «Notification/Reminder — опционально»).
enum Reminders {
    private static let id = "rings.practice.reminder"

    static func update(enabled: Bool, hour: Int, minute: Int) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard enabled else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "Несколько минут тишины"
        content.body = "Дыхание или цигун — сколько получится. Кольцо лишь напоминание, не цель."
        content.sound = .default
        var time = DateComponents()
        time.hour = hour
        time.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
