import Foundation

nonisolated enum LimitKind: String, Codable, CaseIterable, Identifiable {
    case fiveHour, weekly
    var id: String { rawValue }
    var title: String { self == .fiveHour ? "5-hour limit" : "Weekly limit" }
    var shortTitle: String { self == .fiveHour ? "5h" : "Week" }
    /// From the start of a period to its reset.
    var length: TimeInterval { self == .fiveHour ? 5 * 3600 : 7 * 86400 }
}

/// One usage window as last reported by the provider.
nonisolated struct UsageWindow: Codable, Equatable {
    var usedPercentage: Double
    /// nil while no window is running: it starts with the next message.
    var resetsAt: Date?

    /// Two reports of the same reset can differ by this many seconds.
    static let resetShift: TimeInterval = 300
    /// The number that the user sees.
    var rounded: Int { Int(usedPercentage.rounded()) }
    /// False after the reset, when the number is from the period before.
    func isCurrent(_ now: Date) -> Bool { resetsAt.map { $0 > now } ?? true }
}

nonisolated struct UsageSnapshot: Codable, Equatable {
    var capturedAt: Date
    var fiveHour: UsageWindow?
    var weekly: UsageWindow?
    var plan: String?

    static let staleAfter: TimeInterval = 30 * 60
    func isStale(_ now: Date) -> Bool { now.timeIntervalSince(capturedAt) > Self.staleAfter }
    /// The source has probably stopped working for good.
    func isOlderThanADay(_ now: Date) -> Bool { now.timeIntervalSince(capturedAt) > 86400 }

    subscript(kind: LimitKind) -> UsageWindow? {
        get { kind == .fiveHour ? fiveHour : weekly }
        set { if kind == .fiveHour { fiveHour = newValue } else { weekly = newValue } }
    }

    /// Parses the file written by the status line script. Either window may be missing.
    static func parse(_ data: Data) -> UsageSnapshot? {
        struct File: Decodable {
            struct Window: Decodable { var used_percentage: Double?; var resets_at: Double? }
            struct Limits: Decodable { var five_hour: Window?; var seven_day: Window? }
            var captured_at: Double
            var rate_limits: Limits
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        func window(_ w: File.Window?) -> UsageWindow? {
            guard let used = w?.used_percentage, let reset = w?.resets_at, reset > 0 else { return nil }
            return UsageWindow(usedPercentage: min(max(used, 0), 100), resetsAt: Date(timeIntervalSince1970: reset))
        }
        let snapshot = UsageSnapshot(capturedAt: Date(timeIntervalSince1970: file.captured_at),
                                     fiveHour: window(file.rate_limits.five_hour),
                                     weekly: window(file.rate_limits.seven_day))
        return snapshot.fiveHour == nil && snapshot.weekly == nil ? nil : snapshot
    }

    /// Combines a new report with what is already known. Several Claude Code sessions can
    /// write reports, and an idle one may repeat old numbers. Usage only grows inside a window,
    /// so the later reset wins, and for the same reset the higher percentage wins.
    func merging(_ new: UsageSnapshot) -> UsageSnapshot {
        var result = self
        result.plan = new.plan ?? plan
        result.capturedAt = max(capturedAt, new.capturedAt)
        for kind in LimitKind.allCases {
            guard let incoming = new[kind] else { continue }
            guard let known = self[kind] else { result[kind] = incoming; continue }
            guard let newReset = incoming.resetsAt, let knownReset = known.resetsAt else {
                if new.capturedAt >= capturedAt { result[kind] = incoming }
                continue
            }
            let difference = newReset.timeIntervalSince(knownReset)
            if difference > UsageWindow.resetShift {
                result[kind] = incoming
            } else if difference >= -UsageWindow.resetShift {
                result[kind] = UsageWindow(usedPercentage: max(known.usedPercentage, incoming.usedPercentage),
                                           resetsAt: incoming.resetsAt)
            }
        }
        return result
    }
}

/// A duration as the user types it.
struct DurationParts: Equatable {
    var days = 0, hours = 0, minutes = 0

    init(days: Int, hours: Int, minutes: Int) { (self.days, self.hours, self.minutes) = (days, hours, minutes) }
    init(minutes: Int) { self.init(days: minutes / 1440, hours: minutes / 60 % 24, minutes: minutes % 60) }

    /// One step up or down. 59 minutes plus one becomes an hour; a step that would go below zero does nothing.
    static func stepped(_ minutes: Int, by change: Int, limitedTo kind: LimitKind) -> Int {
        let new = minutes + change
        return new < 0 ? minutes : min(new, kind == .fiveHour ? 300 : 7 * 1440)
    }

    /// Total minutes. Each number stays in its own range, and the total inside the window.
    func total(limitedTo kind: LimitKind) -> Int {
        func clamp(_ value: Int, _ top: Int) -> Int { min(max(value, 0), top) }
        if kind == .fiveHour { return min(clamp(hours, 5) * 60 + clamp(minutes, 59), 300) }
        return min(clamp(days, 7) * 1440 + clamp(hours, 23) * 60 + clamp(minutes, 59), 7 * 1440)
    }
}

enum Format {
    /// "3d 4h", "2h 14m", "12m", "<1m"
    static func countdown(to date: Date, from now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds < 60 { return "<1m" }
        let minutes = Int(seconds / 60)
        let (d, h, m) = (minutes / 1440, minutes / 60 % 24, minutes % 60)
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return "\(m)m"
    }

    /// Exact, for a duration the user chose: "1d 2h 30m"
    static func duration(minutes: Int) -> String {
        let p = DurationParts(minutes: minutes)
        let text = [(p.days, "d"), (p.hours, "h"), (p.minutes, "m")].filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ")
        return text.isEmpty ? "0m" : text
    }

    /// For file names: "20261225-140000"
    static func fileStamp(_ date: Date) -> String {
        date.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    /// For the alarms behind the one that is shown.
    static func waiting(_ count: Int) -> String {
        count == 1 ? "1 more alarm is waiting" : "\(count) more alarms are waiting"
    }

    /// A long name must not fill the menu bar.
    static func shortened(_ name: String, to length: Int = 30) -> String {
        name.count > length ? name.prefix(length - 1).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

    /// Time alone for today, otherwise weekday and time; the date too when a week or more away.
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if abs(date.timeIntervalSince(now)) < 6 * 86400 {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}
