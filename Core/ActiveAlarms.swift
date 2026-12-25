import Foundation

/// The planned alarms, the ones that ring now, and the snoozed ones.
/// Several can ring at the same time. Each one stays until the user answers it, and an answer never touches another one.
struct ActiveAlarms: Equatable {
    /// Everything that will ring, the snoozed ones too.
    private(set) var plan: [PlannedAlarm] = []
    /// The one that has waited longest comes first.
    private(set) var ringing: [PlannedAlarm] = []
    private(set) var snoozed: [PlannedAlarm]
    /// The time of the last ring of each alarm.
    private var lastFired: [String: Date] = [:]

    init(snoozed: [PlannedAlarm] = []) { self.snoozed = snoozed }

    /// Replaces the plan. A reported reset time can shift by seconds, so the same reset does not ring twice.
    mutating func replan(_ alarms: [PlannedAlarm]) {
        plan = alarms.filter { alarm in
            guard alarm.id.hasPrefix("reset."), let last = lastFired[alarm.id] else { return true }
            return abs(alarm.fireDate.timeIntervalSince(last)) > 120
        } + snoozed
    }

    /// Takes the alarms that are due out of the plan.
    mutating func takeDue(now: Date) -> [PlannedAlarm] {
        let due = plan.filter { $0.fireDate <= now }
        for alarm in due { lastFired[alarm.id] = alarm.fireDate }
        plan.removeAll { $0.fireDate <= now }
        snoozed.removeAll { $0.fireDate <= now }
        return due
    }

    mutating func ring(_ alarm: PlannedAlarm) {
        if let i = ringing.firstIndex(where: { $0.id == alarm.id }) { ringing[i] = alarm } else { ringing.append(alarm) }
    }

    mutating func stop(_ alarm: PlannedAlarm, now: Date) {
        ringing.removeAll { $0.id == alarm.id }
        // Answered on the notification, before the app itself has seen that it is due.
        for due in plan where due.id == alarm.id && due.fireDate <= now { lastFired[due.id] = due.fireDate }
        plan.removeAll { $0.id == alarm.id && $0.fireDate <= now }
    }

    /// Stops the alarm and plans it once more. Snoozing it again replaces that.
    mutating func snooze(_ alarm: PlannedAlarm, until date: Date, now: Date) {
        stop(alarm, now: now)
        let again = alarm.snoozed(until: date)
        cancelSnooze(again)
        snoozed.append(again)
        plan.append(again)
    }

    mutating func cancelSnooze(_ alarm: PlannedAlarm) {
        snoozed.removeAll { $0.id == alarm.id }
        plan.removeAll { $0.id == alarm.id }
    }

    /// Drops the alarms whose own alarm or account the user has deleted.
    mutating func keepOnly(owners: [UUID]) {
        func isOrphan(_ alarm: PlannedAlarm) -> Bool { !owners.contains { alarm.id.contains($0.uuidString) } }
        plan.removeAll(where: isOrphan)
        ringing.removeAll(where: isOrphan)
        snoozed.removeAll(where: isOrphan)
    }
}
