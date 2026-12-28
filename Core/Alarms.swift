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

/// Reset times the user sets by hand. They count only for a limit without real numbers, see `Account.isReported`.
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
    /// Only for a usage alarm: the highest level that the usage has reached.
    var level: Int?
    /// Only for a usage alarm: the reset. After it, the alarm would no longer be true.
    var expires: Date?
    /// Only for a reset alarm: the user has set the reset by hand.
    var isManual: Bool?
    /// Only for the end of tasks: which ones.
    var tasks: [FinishedTask]?

    /// The id without the mark of a snooze.
    var baseID: String { id.hasPrefix("snooze.") ? String(id.dropFirst("snooze.".count)) : id }

    /// The same alarm, once more at another time. Snoozing it again replaces it.
    func snoozed(until date: Date) -> PlannedAlarm {
        PlannedAlarm(id: "snooze.\(baseID)", title: titleAfterSnooze ?? title, body: level == nil ? body : UsageAlarm.body(reset: expires, now: date),
                     fireDate: date, level: level, expires: expires, tasks: tasks)
    }
}

extension PlannedAlarm {
    /// A usage alarm in two parts: the name of the account, which can be shortened, and the limit with the percentage, which must stay in view.
    var usageParts: (name: String, usage: String)? {
        guard level != nil, let colon = title.range(of: ": ", options: .backwards) else { return nil }
        return (String(title[..<colon.lowerBound]), String(title[colon.upperBound...]))
    }

    /// For a place with little space. A usage alarm keeps at least the beginning of the name, also if it gets a little longer then.
    func title(upTo length: Int) -> String {
        guard let parts = usageParts else { return Format.shortened(title, to: length) }
        return "\(Format.shortened(parts.name, to: max(length - parts.usage.count - 2, 8))): \(parts.usage)"
    }

    /// What a notification carries besides its text, so that Snooze works on it as in the app.
    var userInfo: [String: Any] {
        var info: [String: Any] = [:]
        info["titleAfterSnooze"] = titleAfterSnooze
        info["level"] = level
        info["expires"] = expires
        return info
    }

    nonisolated init(id: String, title: String, body: String, fireDate: Date, userInfo: [AnyHashable: Any]) {
        self.init(id: id, title: title, body: body, fireDate: fireDate, titleAfterSnooze: userInfo["titleAfterSnooze"] as? String,
                  level: userInfo["level"] as? Int, expires: userInfo["expires"] as? Date)
    }
}

enum AlarmPlanner {
    static func plan(accounts: [Account], reset: (Account, LimitKind) -> Date?, isManual: (Account, LimitKind) -> Bool = { _, _ in false },
                     custom: [CustomAlarm], now: Date, calendar: Calendar) -> [PlannedAlarm] {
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
                titleAfterSnooze: alarm.minutesBefore == 0 ? nil : "\(account.title): \(kind.title)",
                isManual: isManual(account, kind) ? true : nil))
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
