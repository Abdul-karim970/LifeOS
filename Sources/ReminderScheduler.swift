import Foundation
import UserNotifications
import CryptoKit

// Reminder notifications are owned by macOS, not a WebView timer.
// All coordinator state is accessed on the main queue.
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let prefix = "lifeos.reminder."
    private let category = "LIFEOS_REMINDER"
    private let snoozeAction = "LIFEOS_SNOOZE_5"
    private let dismissAction = "LIFEOS_DISMISS"
    private var reminders: [String: Entry] = [:]
    private var dirty = false
    private var syncing = false
    private var prompting = false
    private let inform: (String) -> Void
    private struct Entry {
        let identifier: String
        let title: String
        let date: Date
        let zone: TimeZone
    }

    init(inform: @escaping (String) -> Void) {
        self.inform = inform
        super.init()
        center.delegate = self
        let actions = [
            UNNotificationAction(identifier: snoozeAction, title: "Snooze 5 min", options: []),
            UNNotificationAction(identifier: dismissAction, title: "Dismiss", options: [])
        ]
        center.setNotificationCategories([UNNotificationCategory(identifier: category, actions: actions,
                                                                  intentIdentifiers: [], options: [.customDismissAction])])
    }

    private func date(_ day: String, _ time: String, zone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.isLenient = false
        let raw = day + " " + time
        guard let value = formatter.date(from: raw), formatter.string(from: value) == raw else { return nil }
        return value
    }

    func loadWorkspace(_ data: Data) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let records = root["reminders"] as? [[String: Any]] else { return }
        let zone = TimeZone.current
        var entries: [String: Entry] = [:]
        for item in records {
            guard item["done"] as? Bool != true,
                  let id = item["id"] as? String,
                  let title = item["title"] as? String, !title.isEmpty,
                  let day = item["date"] as? String,
                  let time = item["time"] as? String,
                  let when = date(day, time, zone: zone) else { continue }
            // Changing title/date/time cancels the old request and its snooze.
            let encoded = (try? JSONSerialization.data(withJSONObject: [id, title, day, time, zone.identifier])) ?? Data()
            let hash = SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()
            let identifier = prefix + hash
            entries[identifier] = Entry(identifier: identifier, title: title, date: when, zone: zone)
        }
        reminders = entries
        refresh()
    }

    private func authorized(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional
    }

    // Call on startup/activation and after saves. Reconcile sequentially, so rapid UI/Dot edits
    // cannot resurrect an obsolete notification from an earlier state.
    func refresh() {
        dirty = true
        guard !syncing else { return }
        syncing = true
        dirty = false
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard self.authorized(settings.authorizationStatus) else { self.finishSync(); return }
                self.reconcile()
            }
        }
    }

    private func finishSync() {
        syncing = false
        if dirty { refresh() }
    }

    private func content(_ entry: Entry) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = entry.title
        content.body = "LifeOS reminder"
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = ["reminderIdentifier": entry.identifier]
        return content
    }

    private func reconcile() {
        center.getPendingNotificationRequests { [weak self] pending in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let current = self.reminders
                let allValid = Set(current.keys.flatMap { [$0, $0 + ".snooze"] })
                let obsolete = pending.filter { $0.identifier.hasPrefix(self.prefix) && !allValid.contains($0.identifier) }.map { $0.identifier }
                if !obsolete.isEmpty { self.center.removePendingNotificationRequests(withIdentifiers: obsolete) }
                let existing = Set(pending.map { $0.identifier })
                let now = Date()
                let group = DispatchGroup()
                var failed = false
                for entry in current.values where entry.date > now && !existing.contains(entry.identifier) {
                    var cal = Calendar(identifier: .gregorian)
                    cal.timeZone = entry.zone
                    var components = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: entry.date)
                    components.calendar = cal
                    components.timeZone = entry.zone
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                    let request = UNNotificationRequest(identifier: entry.identifier, content: self.content(entry), trigger: trigger)
                    group.enter()
                    self.center.add(request) { error in
                        DispatchQueue.main.async {
                            if error != nil { failed = true }
                            group.leave()
                        }
                    }
                }
                // Remove stale delivered alerts when completed, edited, or deleted.
                group.enter()
                self.center.getDeliveredNotifications { delivered in
                    DispatchQueue.main.async {
                        let old = delivered.map { $0.request.identifier }.filter { $0.hasPrefix(self.prefix) && !allValid.contains($0) }
                        if !old.isEmpty { self.center.removeDeliveredNotifications(withIdentifiers: old) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) {
                    if failed { self.inform("Some reminders could not be scheduled. Check Notifications settings.") }
                    self.finishSync()
                }
            }
        }
    }

    func requestPermission(test: Bool = false, report: Bool = true) {
        guard !prompting else { return }
        prompting = true
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if settings.authorizationStatus == .notDetermined {
                    self.center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                        DispatchQueue.main.async {
                            self.prompting = false
                            if granted && error == nil {
                                self.refresh()
                                if test { self.scheduleTest() }
                                else if report { self.inform("LifeOS notifications enabled.") }
                            } else if report || test { self.inform("Allow LifeOS in System Settings > Notifications.") }
                        }
                    }
                } else {
                    self.prompting = false
                    if self.authorized(settings.authorizationStatus) {
                        self.refresh()
                        if test { self.scheduleTest() }
                        else if report { self.inform("LifeOS notifications enabled.") }
                    } else if report || test { self.inform("Allow LifeOS in System Settings > Notifications.") }
                }
            }
        }
    }

    private func scheduleTest() {
        let content = UNMutableNotificationContent()
        content.title = "LifeOS test reminder"
        content.body = "Your Mac notification and sound test."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "lifeos.test." + UUID().uuidString,
                                         content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))) { [weak self] error in
            DispatchQueue.main.async {
                self?.inform(error == nil ? "Test notification scheduled in 5 seconds." : "Could not schedule the test notification.")
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            let request = response.notification.request
            if response.actionIdentifier == self.snoozeAction,
               let base = request.content.userInfo["reminderIdentifier"] as? String,
               let entry = self.reminders[base] {
                // Reuse one snooze ID per reminder generation. Dismiss never completes the source item.
                let snoozed = UNNotificationRequest(identifier: base + ".snooze",
                                                     content: self.content(entry),
                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false))
                self.center.add(snoozed) { error in
                    if error == nil { self.center.removeDeliveredNotifications(withIdentifiers: [request.identifier]) }
                    else { DispatchQueue.main.async { self.inform("Unable to snooze reminder.") } }
                    completionHandler()
                }
                return
            }
            if response.actionIdentifier == self.dismissAction || response.actionIdentifier == UNNotificationDismissActionIdentifier {
                self.center.removeDeliveredNotifications(withIdentifiers: [request.identifier])
            }
            completionHandler()
        }
    }
}
