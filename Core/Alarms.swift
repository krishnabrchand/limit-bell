import Foundation

struct ResetAlarm: Codable, Equatable {
    var isEnabled = false
    var minutesBefore = 0
}

struct CustomAlarm: Codable, Equatable, Identifiable {
    enum Repeat: String, Codable, CaseIterable, Identifiable {
        case never, daily, weekly
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }
    var id = UUID()
    var label = ""
    var date: Date
    var repeats = Repeat.never
    var isEnabled = true
    /// The description, as the user typed it. Optional, because alarms saved by older versions do not have it.
    var note: String?

    /// The description without empty space around it; nil when there is nothing to show.
    var noteText: String? {
        let text = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// Calendar components that identify a repeating alarm; nil for a one-time alarm.
    func repeatComponents(_ calendar: Calendar) -> DateComponents? {
        switch repeats {
        case .never: nil
        case .daily: calendar.dateComponents([.hour, .minute], from: date)
        case .weekly: calendar.dateComponents([.weekday, .hour, .minute], from: date)
        }
    }

    func nextFire(after now: Date, calendar: Calendar) -> Date? {
        guard isEnabled else { return nil }
        if let components = repeatComponents(calendar) {
            return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
        }
        return date > now ? date : nil
    }
}

/// Reset times the user sets by hand. When enabled, they replace the reported time.
struct ManualTimes: Codable, Equatable {
    var fiveHourEnabled = false
    var fiveHourReset = Date.distantPast
    var weeklyEnabled = false
    /// 1 = Sunday, as in Calendar.
    var weekday = 2
    var hour = 9
    var minute = 0

    func isEnabled(_ kind: LimitKind) -> Bool { kind == .fiveHour ? fiveHourEnabled : weeklyEnabled }

    func reset(_ kind: LimitKind, now: Date, calendar: Calendar) -> Date? {
        guard isEnabled(kind) else { return nil }
        if kind == .fiveHour { return fiveHourReset }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, weekday: weekday),
                                 matchingPolicy: .nextTime)
    }

    /// Sets the reset to a time from now, as in "resets in 3 days, 4 hours".
    mutating func setReset(_ kind: LimitKind, minutesFromNow minutes: Int, now: Date, calendar: Calendar) {
        let reset = now.addingTimeInterval(Double(minutes * 60))
        if kind == .fiveHour {
            fiveHourReset = reset
        } else {
            let parts = calendar.dateComponents([.weekday, .hour, .minute], from: reset)
            (weekday, hour, minute) = (parts.weekday!, parts.hour!, parts.minute!)
        }
    }

    /// The next time the clock shows the hour and minute of `time`.
    static func nextOccurrence(ofTimeIn time: Date, after now: Date, calendar: Calendar) -> Date {
        calendar.nextDate(after: now, matching: calendar.dateComponents([.hour, .minute], from: time),
                          matchingPolicy: .nextTime) ?? time
    }
}

struct PlannedAlarm: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var body: String
    var fireDate: Date
    var repeatComponents: DateComponents?
    /// Replaces a title that is only true at the first ring, such as "resets in 10m".
    var titleAfterSnooze: String?

    /// The id without the mark of a snooze.
    var baseID: String { id.hasPrefix("snooze.") ? String(id.dropFirst("snooze.".count)) : id }

    /// The same alarm, once more at another time. Snoozing it again replaces it.
    func snoozed(until date: Date) -> PlannedAlarm {
        PlannedAlarm(id: "snooze.\(baseID)", title: titleAfterSnooze ?? title, body: body, fireDate: date)
    }
}

enum AlarmPlanner {
    static func plan(accounts: [Account], reset: (Account, LimitKind) -> Date?, custom: [CustomAlarm],
                     now: Date, calendar: Calendar) -> [PlannedAlarm] {
        var result: [PlannedAlarm] = []
        for account in accounts { for kind in LimitKind.allCases {
            let alarm = account[alarm: kind]
            guard alarm.isEnabled, let reset = reset(account, kind) else { continue }
            let fire = reset.addingTimeInterval(Double(-alarm.minutesBefore * 60))
            guard fire > now else { continue }
            let time = Format.moment(reset, now: fire, calendar: calendar)
            result.append(PlannedAlarm(
                id: "reset.\(account.id.uuidString).\(kind.rawValue)",
                title: alarm.minutesBefore == 0 ? "\(account.title): \(kind.title) reset" : "\(account.title): \(kind.title) resets in \(Format.duration(minutes: alarm.minutesBefore))",
                body: alarm.minutesBefore == 0 ? "Your usage is available again." : "Reset: \(time).",
                fireDate: fire,
                titleAfterSnooze: alarm.minutesBefore == 0 ? nil : "\(account.title): \(kind.title)"))
        } }
        for alarm in custom {
            guard let fire = alarm.nextFire(after: now, calendar: calendar) else { continue }
            result.append(PlannedAlarm(id: "custom.\(alarm.id.uuidString)",
                                       title: alarm.label.isEmpty ? "Alarm" : alarm.label,
                                       body: alarm.noteText ?? "LimitBell alarm", fireDate: fire,
                                       repeatComponents: alarm.repeatComponents(calendar)))
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }
}
