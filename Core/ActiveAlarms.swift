import Foundation

/// The planned alarms, the ones that ring now, the snoozed ones, and the ones that came too late to ring.
/// Several can ring at the same time. Each one stays until the user answers it, and an answer never touches another one.
struct ActiveAlarms: Equatable {
    /// Everything that will ring, the snoozed ones too.
    private(set) var plan: [PlannedAlarm] = []
    /// The one that has waited longest comes first.
    private(set) var ringing: [PlannedAlarm] = []
    private(set) var snoozed: [PlannedAlarm]
    /// Only shown, until the user has seen them.
    private(set) var missed: [PlannedAlarm]
    /// The last ring of each alarm.
    private var lastFired: [String: PlannedAlarm] = [:]
    /// The alarms that rang when LimitBell closed, until they ring again.
    private var unanswered: [PlannedAlarm]

    /// Continues after a restart. An alarm that nobody had answered is due at once, and so is a snooze that ended in the meantime.
    init(ringing: [PlannedAlarm] = [], snoozed: [PlannedAlarm] = [], missed: [PlannedAlarm] = []) {
        (self.snoozed, self.missed, unanswered) = (snoozed, missed, ringing)
        plan = ringing + snoozed
    }

    /// If the clock was set back, the time of an unanswered alarm can be in the future again. It has rung before, so it does not
    /// wait for that time. It keeps the time, so that `replan` still knows the reset that it was for.
    private func isDue(_ alarm: PlannedAlarm, _ now: Date) -> Bool { alarm.fireDate <= now || unanswered.contains(alarm) }

    /// Replaces the plan. A reported reset time can shift by seconds, so the same reset does not ring twice. A time set by hand is
    /// less exact. If the reported one takes its place just after the alarm, this is still the same reset.
    mutating func replan(_ alarms: [PlannedAlarm]) {
        plan = alarms.filter { alarm in
            guard alarm.id.hasPrefix("reset."), let last = lastFired[alarm.id] else { return true }
            return abs(alarm.fireDate.timeIntervalSince(last.fireDate)) > (alarm.isManual == last.isManual ? 120 : UsageWindow.resetShift)
        } + snoozed
    }

    /// Takes the alarms that are due out of the plan, the oldest first. A usage alarm is over at the reset, also if nobody has answered it.
    mutating func takeDue(now: Date) -> [PlannedAlarm] {
        drop { $0.expires.map { $0 <= now } ?? false }
        var due = plan.filter { isDue($0, now) }.sorted { $0.fireDate < $1.fireDate }
        for alarm in due { lastFired[alarm.id] = alarm }
        plan.removeAll(where: due.contains)
        snoozed.removeAll { $0.fireDate <= now }
        unanswered = []
        // It can ring later than planned, and then less time is left.
        for i in due.indices where due[i].level != nil { due[i].body = UsageAlarm.body(reset: due[i].expires, now: now) }
        return due
    }

    /// A repeating alarm can be due again while its snooze still rings. It is one alarm, and needs one answer.
    mutating func ring(_ alarm: PlannedAlarm) {
        if let i = ringing.firstIndex(where: { $0.baseID == alarm.baseID }) { ringing[i] = alarm } else { ringing.append(alarm) }
    }

    mutating func miss(_ alarm: PlannedAlarm) {
        missed.removeAll { $0.baseID == alarm.baseID }
        missed.append(alarm)
    }

    mutating func dismissMissed(_ alarm: PlannedAlarm) { missed.removeAll { $0.id == alarm.id } }

    mutating func stop(_ alarm: PlannedAlarm, now: Date) {
        ringing.removeAll { $0.baseID == alarm.baseID }
        // Answered on the notification, before the app itself has seen that it is due.
        let due = plan.filter { $0.baseID == alarm.baseID && isDue($0, now) }
        for alarm in due { lastFired[alarm.id] = alarm }
        plan.removeAll(where: due.contains)
        unanswered.removeAll(where: due.contains)
    }

    /// After each reading. The alarms of an ended period go. A new level replaces the older alarm of the same limit: one that waits
    /// goes now, and one that rings gets the new text in `ring`. If there is no new level, a snoozed alarm still gets the newest number.
    mutating func update(with reading: UsageWatch.Reading) {
        drop { reading.ended.contains($0.baseID) }
        let replaced = Set(reading.reached.map(\.id))
        plan.removeAll { replaced.contains($0.baseID) }
        snoozed.removeAll { replaced.contains($0.baseID) }
        missed.removeAll { replaced.contains($0.baseID) }
        for alarm in reading.unchanged {
            guard let i = snoozed.firstIndex(where: { $0.baseID == alarm.id }) else { continue }
            var new = alarm.snoozed(until: snoozed[i].fireDate)
            new.level = snoozed[i].level
            plan.removeAll { $0.id == new.id }
            plan.append(new)
            snoozed[i] = new
        }
        // When it started to ring, the reset was not known, or only the one of the period before.
        for i in ringing.indices where ringing[i].level != nil {
            guard let known = reading.unchanged.first(where: { $0.id == ringing[i].baseID }), let end = known.expires,
                  ringing[i].expires.map({ end.timeIntervalSince($0) > UsageWindow.resetShift }) ?? true else { continue }
            (ringing[i].body, ringing[i].expires) = (known.body, end)
        }
    }

    /// Stops the alarm and plans it once more. Snoozing it again replaces that. A usage alarm does not ring again after the reset.
    mutating func snooze(_ alarm: PlannedAlarm, until date: Date, now: Date) {
        stop(alarm, now: now)
        if let end = alarm.expires, end <= date { return }
        let again = alarm.snoozed(until: date)
        cancelSnooze(again)
        snoozed.append(again)
        plan.append(again)
    }

    mutating func cancelSnooze(_ alarm: PlannedAlarm) {
        snoozed.removeAll { $0.id == alarm.id }
        plan.removeAll { $0.id == alarm.id }
    }

    /// Drops the alarms whose own alarm or account the user has deleted. The alarms for tasks belong to none.
    mutating func keepOnly(owners: [UUID]) {
        drop { alarm in !alarm.baseID.hasPrefix("tasks.") && !owners.contains { alarm.id.contains($0.uuidString) } }
    }

    /// Changes the alarms for tasks where they are, or drops them.
    mutating func updateTasks(_ change: (PlannedAlarm) -> PlannedAlarm?) {
        func changed(_ list: [PlannedAlarm]) -> [PlannedAlarm] { list.compactMap { $0.baseID.hasPrefix("tasks.") ? change($0) : $0 } }
        (plan, ringing, snoozed, missed, unanswered) = (changed(plan), changed(ringing), changed(snoozed), changed(missed), changed(unanswered))
    }

    /// The new alarm for tasks replaces an older one that waits. One that rings gets the new text in `ring`.
    /// "All done" also replaces the one for single tasks.
    mutating func makeWay(for alarm: PlannedAlarm) {
        plan.removeAll { $0.baseID == alarm.baseID }
        snoozed.removeAll { $0.baseID == alarm.baseID }
        missed.removeAll { $0.baseID == alarm.baseID }
        if alarm.baseID == PlannedAlarm.allTasksID { drop { $0.baseID == PlannedAlarm.eachTaskID } }
    }

    mutating func drop(where isOver: (PlannedAlarm) -> Bool) {
        plan.removeAll(where: isOver)
        ringing.removeAll(where: isOver)
        snoozed.removeAll(where: isOver)
        missed.removeAll(where: isOver)
    }
}

/// A row of the panel with a button that answers an alarm. Two rows are equal if the user sees the same alarm in the same way.
struct AlarmRow: Equatable {
    enum Kind { case ringing, more, missed, snoozed }
    let kind: Kind
    private let texts: [String]
    /// Only a missed or snoozed alarm shows its time.
    private let time: Date?

    init(_ kind: Kind, _ alarm: PlannedAlarm? = nil) {
        self.kind = kind
        texts = alarm.map { [$0.baseID, $0.title, $0.body] } ?? []
        time = kind == .ringing ? nil : alarm?.fireDate
    }
}

extension ActiveAlarms {
    /// More banners than this would push the rest of the panel away.
    static let mostBanners = 3

    /// The first ringing alarm, and how many more there are.
    var menuBarTitle: String? { ringing.first.map { $0.title(upTo: 30) + (ringing.count > 1 ? " +\(ringing.count - 1)" : "") } }

    /// The rows from the top of the panel. The first ringing alarm is also the one in the alarm window.
    var rows: [AlarmRow] {
        ringing.prefix(Self.mostBanners).map { AlarmRow(.ringing, $0) } + (ringing.count > Self.mostBanners ? [AlarmRow(.more)] : [])
            + missed.map { AlarmRow(.missed, $0) } + snoozed.map { AlarmRow(.snoozed, $0) }
    }
}

/// After an answer, the next alarm is at once in the same place. The second click of a double-click, or a key that is
/// held down, must not answer that one too. The same is true for a row that another alarm has pushed under the pointer.
/// All times are the uptime of the Mac, not the time of day, because the clock can be set back while an alarm rings.
struct AnswerPause {
    private static let length = 0.5
    /// Since when each row is in its place.
    private var rows: [(row: AlarmRow, since: TimeInterval)]
    private var start = -TimeInterval.infinity

    init(rows: [AlarmRow] = []) { self.rows = rows.map { ($0, -.infinity) } }

    /// Every button waits.
    mutating func begin(uptime: TimeInterval) { start = uptime }

    /// Only the rows that are new or have moved wait: those below the first difference. A new alarm behind the others leaves them in place.
    mutating func place(_ new: [AlarmRow], uptime: TimeInterval) {
        let same = zip(rows, new).prefix { $0.row == $1 }.count
        rows = rows.prefix(same) + new.dropFirst(same).map { ($0, uptime) }
    }

    func allowsAnswer(in row: AlarmRow, uptime: TimeInterval, isRepeatedKey: Bool) -> Bool {
        let since = rows.first { $0.row == row }?.since ?? -.infinity
        return !isRepeatedKey && uptime - max(start, since) > Self.length
    }
}
