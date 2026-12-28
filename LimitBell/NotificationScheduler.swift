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
        #if DEBUG
        if actsAsAuthorized { return }
        #endif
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
            let trigger: UNNotificationTrigger = if let components = alarm.repeatComponents {
                UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            } else {
                UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alarm.fireDate), repeats: false)
            }
            center.add(UNNotificationRequest(identifier: alarm.id, content: content(alarm, soundName), trigger: trigger))
        }
        scheduled = alarms
        scheduledSound = soundName
    }

    /// Shows the notification at once. It replaces an older one of the same limit. Without a sound name, it is a silent banner without buttons.
    func deliver(_ alarm: PlannedAlarm, soundName: String?) {
        #if DEBUG
        delivered.append(alarm)
        #endif
        guard isSchedulingEnabled else { return }
        center.add(UNNotificationRequest(identifier: alarm.id, content: content(alarm, soundName), trigger: nil))
    }

    #if DEBUG
    /// For the checks, because macOS does not allow notifications for this build.
    @ObservationIgnored private(set) var delivered: [PlannedAlarm] = []
    @ObservationIgnored private var actsAsAuthorized = false
    func actAsAuthorized() { (isAuthorized, actsAsAuthorized) = (true, true) }
    #endif

    private func content(_ alarm: PlannedAlarm, _ soundName: String?) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        // macOS cuts a long title off at the end, where the percentage is.
        content.title = alarm.usageParts == nil ? alarm.title : alarm.title(upTo: 40)
        content.body = alarm.body
        guard let soundName else { return content }
        content.categoryIdentifier = "alarm"
        content.userInfo = alarm.userInfo
        content.sound = UNNotificationSound(named: UNNotificationSoundName("\(soundName).aiff"))
        return content
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Clicking, dismissing or pressing Stop on the notification silences its own alarm, no other one. Snooze also plans it again.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        let alarm = PlannedAlarm(id: request.identifier, title: request.content.title, body: request.content.body, fireDate: response.notification.date,
                                 userInfo: request.content.userInfo)
        let snoozes = response.actionIdentifier == "snooze"
        await MainActor.run { if snoozes { onSnooze(alarm) } else { onStop(alarm) } }
    }
}
