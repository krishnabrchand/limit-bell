import Observation
import UserNotifications

/// Hands planned alarms to macOS, so that they also arrive when LimitBell is not running.
@Observable final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    private(set) var isAuthorized = false
    private(set) var isDenied = false
    private(set) var requestError: String?
    @ObservationIgnored var onStop: (PlannedAlarm) -> Void = { _ in }
    @ObservationIgnored var onSnooze: (PlannedAlarm) -> Void = { _ in }
    /// Off while drawing snapshots, so that sample alarms never reach the real schedule.
    @ObservationIgnored var isSchedulingEnabled = true
    @ObservationIgnored private var scheduled: [PlannedAlarm]?
    @ObservationIgnored private var scheduledSound = ""
    @ObservationIgnored private var center: UNUserNotificationCenter { .current() }

    func activate() {
        center.delegate = self
        let actions = [UNNotificationAction(identifier: "stop", title: "Stop"), UNNotificationAction(identifier: "snooze", title: "Snooze")]
        center.setNotificationCategories([UNNotificationCategory(identifier: "alarm", actions: actions, intentIdentifiers: [], options: .customDismissAction)])
        Task { await updateStatus() }
    }

    func updateStatus() async {
        let status = await center.notificationSettings().authorizationStatus
        let authorized = status == .authorized || status == .provisional
        if authorized && !isAuthorized { scheduled = nil } // schedule again now that it is permitted
        isAuthorized = authorized
        // macOS can also report "denied" for an app that has never asked.
        isDenied = status == .denied && UserDefaults.standard.bool(forKey: "askedForNotifications")
    }

    func requestPermission() {
        Task {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                requestError = nil
            } catch {
                requestError = error.localizedDescription
            }
            UserDefaults.standard.set(true, forKey: "askedForNotifications")
            await updateStatus()
        }
    }

    func sync(_ alarms: [PlannedAlarm], soundName: String, now: Date) {
        guard isSchedulingEnabled else { return }
        guard alarms != scheduled || soundName != scheduledSound else { return }
        if let old = scheduled {
            // One that is due right now must still be delivered, so only future ones are removed.
            let kept = Set(alarms.map(\.id))
            center.removePendingNotificationRequests(withIdentifiers: old.filter { $0.fireDate > now && !kept.contains($0.id) }.map(\.id))
        } else {
            center.removeAllPendingNotificationRequests()
        }
        for alarm in alarms where scheduled?.contains(alarm) != true || soundName != scheduledSound {
            let content = UNMutableNotificationContent()
            content.title = alarm.title
            content.body = alarm.body
            content.categoryIdentifier = "alarm"
            if let title = alarm.titleAfterSnooze { content.userInfo = ["titleAfterSnooze": title] }
            content.sound = UNNotificationSound(named: UNNotificationSoundName("\(soundName).aiff"))
            let trigger: UNNotificationTrigger = if let components = alarm.repeatComponents {
                UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            } else {
                UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alarm.fireDate), repeats: false)
            }
            center.add(UNNotificationRequest(identifier: alarm.id, content: content, trigger: trigger))
        }
        scheduled = alarms
        scheduledSound = soundName
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Clicking, dismissing or pressing Stop on the notification silences its own alarm, no other one. Snooze also plans it again.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        let alarm = PlannedAlarm(id: request.identifier, title: request.content.title, body: request.content.body, fireDate: response.notification.date,
                                 titleAfterSnooze: request.content.userInfo["titleAfterSnooze"] as? String)
        let snoozes = response.actionIdentifier == "snooze"
        await MainActor.run { if snoozes { onSnooze(alarm) } else { onStop(alarm) } }
    }
}
