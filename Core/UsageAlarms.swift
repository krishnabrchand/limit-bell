import Foundation

/// The percentages at which an alarm rings for one limit: sorted, and each one only once.
struct UsageLevels: Codable, Equatable {
    static let range = 1...100
    /// More would fill the card.
    static let most = 10
    let percentages: [Int]

    init(_ percentages: [Int] = []) {
        self.percentages = Array(Set(percentages.filter(Self.range.contains)).sorted().prefix(Self.most))
    }

    /// Never fails. An entry that is not a number costs only itself, and never the account that it belongs to.
    init(from decoder: Decoder) {
        struct Entry: Decodable {
            let number: Int?
            init(from decoder: Decoder) { number = try? decoder.singleValueContainer().decode(Int.self) }
        }
        self.init(((try? [Entry](from: decoder)) ?? []).compactMap(\.number))
    }

    func encode(to encoder: Encoder) throws { try percentages.encode(to: encoder) }

    /// A useful number for a new level: one that can still ring, if there is one.
    func suggestion(above used: Int) -> Int? {
        guard percentages.count < Self.most else { return nil }
        let free = ([50, 60, 70, 80, 90, 100, 40, 30, 20, 10] + Self.range).filter { !percentages.contains($0) }
        return free.first { $0 > used } ?? free.first
    }

    /// Another number for one level. Nothing changes if the number is not possible or already in the list, so no level gets lost.
    /// A step up or down therefore stops before the next level, and the order stays.
    func replacing(_ level: Int, with new: Int) -> UsageLevels {
        guard Self.range.contains(new), !percentages.contains(new) else { return self }
        return UsageLevels(percentages.map { $0 == level ? new : $0 })
    }
}

extension Account {
    subscript(levels kind: LimitKind) -> UsageLevels {
        get { (kind == .fiveHour ? fiveHourLevels : weeklyLevels) ?? UsageLevels() }
        set {
            let new = newValue.percentages.isEmpty ? nil : newValue
            if kind == .fiveHour { fiveHourLevels = new } else { weeklyLevels = new }
        }
    }
}

extension Preferences {
    /// Only for a limit whose numbers LimitBell reads itself. A shared login belongs to the first account.
    func allowsUsageAlarms(_ account: Account, _ kind: LimitKind) -> Bool {
        account.activeSource != nil && (kind == .weekly || account.limits != .weeklyOnly) && accountSharingFolder(with: account) == nil
    }

    /// False for a usage alarm whose level, limit or account the user has removed in the meantime.
    func wants(_ alarm: PlannedAlarm) -> Bool {
        guard let level = alarm.level else { return true }
        return accounts.contains { account in
            LimitKind.allCases.contains {
                alarm.baseID == UsageAlarm.id(account.id, $0) && allowsUsageAlarms(account, $0) && account[levels: $0].percentages.contains(level)
            }
        }
    }

    /// "Work". With the provider if another account has the same name.
    func alarmName(of account: Account) -> String {
        accounts.contains { $0.id != account.id && $0.shortTitle == account.shortTitle } ? account.title : account.shortTitle
    }
}

/// There is one usage alarm for each limit of an account, whatever the number of levels.
enum UsageAlarm {
    static func id(_ account: UUID, _ kind: LimitKind) -> String { "usage.\(account.uuidString).\(kind.rawValue)" }

    static func belongs(_ alarm: PlannedAlarm, to account: UUID) -> Bool { LimitKind.allCases.contains { alarm.baseID == id(account, $0) } }

    static func body(reset: Date?, now: Date) -> String {
        guard let reset else { return "The reset time is not known yet." }
        let at = Calendar.current.isDate(reset, inSameDayAs: now) ? "at " : ""
        return "Resets \(at)\(Format.moment(reset, now: now)), in \(Format.countdown(to: reset, from: now))."
    }
}

/// How far one limit has come in one period.
struct UsageProgress: Codable, Equatable {
    /// The reset that the provider reported, never a time set by hand. nil while it is not known.
    var reset: Date?
    /// The highest number of this period, rounded as the user sees it. The levels up to here have had their chance.
    var reached: Int
    /// When the usage was last measured to have grown, in a report without a reset time. The period of that number is found out later.
    var grewAt: Date?
    /// The levels that the user added when the number on the screen was already that high. They wait for the next period.
    var waiting: Set<Int>?

    /// The usual shift of a reported reset time is a few seconds. A new period always has a later reset than the old one.
    func isOver(_ window: UsageWindow, _ kind: LimitKind, measured: Date) -> Bool {
        guard let new = window.resetsAt else {
            // Without a time, 0% means that no period runs. Any other period has not ended when it is measured.
            return reset.map { $0 <= measured } ?? (window.rounded == 0 || startsLater(measured, kind) ?? false)
        }
        if let reset, new.timeIntervalSince(reset) <= UsageWindow.resetShift { return false }
        return startsLater(new, kind) ?? (reset != nil)
    }

    /// The usage can already have grown in the period that ends at `end`, before its reset was known. Then nothing is over. It is
    /// over only if that period has clearly started later, or not before the old reset. A lower number alone can be a correction
    /// by the provider. nil if no number without a time is known.
    private func startsLater(_ end: Date, _ kind: LimitKind) -> Bool? {
        guard let grewAt else { return nil }
        let start = end - kind.length, shift = UsageWindow.resetShift
        return start > grewAt + shift || reset.map { start > $0 - shift } ?? false
    }

    private func hasEnded(_ now: Date) -> Bool { reset.map { $0 <= now } ?? false }

    func reached(at now: Date) -> Int { hasEnded(now) ? 0 : reached }

    /// This level rings no more before the reset.
    func isSpent(_ level: Int, at now: Date) -> Bool { !hasEnded(now) && (level <= reached || waiting?.contains(level) == true) }
}

/// Finds out when the usage has reached a level that the user chose. It does not remember single levels, but how far the usage
/// has come. So a number that goes down and up again rings nothing, and neither does a level that comes too late for this period.
struct UsageWatch: Codable, Equatable {
    struct Reading {
        /// To ring now. One alarm for each limit, also if the usage has passed several levels.
        var reached: [PlannedAlarm] = []
        /// No new level: only the newest text, for an alarm that is snoozed.
        var unchanged: [PlannedAlarm] = []
        /// The limits whose old period has ended.
        var ended: Set<String> = []
    }

    private var progress: [String: UsageProgress] = [:]

    /// Starts from the numbers that were saved before there were usage alarms.
    mutating func begin(with usage: [UUID: UsageSnapshot]) {
        for (account, snapshot) in usage {
            for kind in LimitKind.allCases where progress[UsageAlarm.id(account, kind)] == nil {
                progress[UsageAlarm.id(account, kind)] = snapshot[kind].map {
                    UsageProgress(reset: $0.resetsAt, reached: $0.rounded, grewAt: $0.resetsAt == nil ? snapshot.capturedAt : nil)
                }
            }
        }
    }

    /// `report` has just arrived, and `shown` is what the panel shows because of it. Old numbers ring nothing.
    mutating func read(_ report: UsageSnapshot, shown: UsageSnapshot, of account: Account, in preferences: Preferences, now: Date) -> Reading {
        var result = Reading()
        guard !report.isStale(now) else { return result }
        for kind in LimitKind.allCases where report[kind] != nil {
            guard let window = shown[kind], window.isCurrent(now) else { continue }
            let id = UsageAlarm.id(account.id, kind), known = progress[id]
            let isOver = known?.isOver(window, kind, measured: report.capturedAt) ?? false
            // Without any earlier number, nobody knows when the usage passed a level. So the first one rings nothing.
            let before = isOver ? 0 : known?.reached ?? window.rounded
            var new = UsageProgress(reset: isOver ? window.resetsAt : [known?.reset, window.resetsAt].compactMap(\.self).max(),
                                    reached: max(before, window.rounded), grewAt: isOver ? nil : known?.grewAt, waiting: isOver ? nil : known?.waiting)
            if window.resetsAt == nil, known == nil || isOver || window.rounded > before { new.grewAt = report.capturedAt }
            progress[id] = new
            if isOver { result.ended.insert(id) }
            guard preferences.allowsUsageAlarms(account, kind) else { continue }
            let level = account[levels: kind].percentages.last { $0 <= new.reached && new.waiting?.contains($0) != true }
            let reset = window.resetsAt ?? new.reset
            let alarm = PlannedAlarm(id: id, title: "\(preferences.alarmName(of: account)): \(kind.title) at \(new.reached)%",
                                     body: UsageAlarm.body(reset: reset, now: now), fireDate: now, level: level, expires: reset)
            if let level, level > before { result.reached.append(alarm) } else { result.unchanged.append(alarm) }
        }
        return result
    }

    /// The limits that have ever had numbers from this login.
    func known(_ account: UUID) -> Set<LimitKind> { Set(LimitKind.allCases.filter { progress[UsageAlarm.id(account, $0)] != nil }) }

    /// The levels that ring no more in this period.
    func spent(_ account: Account, _ kind: LimitKind, now: Date) -> [Int] {
        account[levels: kind].percentages.filter { progress[UsageAlarm.id(account.id, kind)]?.isSpent($0, at: now) ?? false }
    }

    /// The highest number of this period.
    func reached(_ account: Account, _ kind: LimitKind, now: Date) -> Int { progress[UsageAlarm.id(account.id, kind)]?.reached(at: now) ?? 0 }

    /// A new level that is not above the number on the screen waits for the next period. That number can be newer than
    /// the progress, because an old report is shown but rings nothing. The older levels can still ring for it.
    mutating func levelsChanged(from old: Preferences, to new: Preferences, shown usage: [UUID: UsageSnapshot], now: Date) {
        for account in new.accounts {
            for kind in LimitKind.allCases {
                let id = UsageAlarm.id(account.id, kind), levels = account[levels: kind].percentages
                let before = old.accounts.first { $0.id == account.id }?[levels: kind].percentages ?? []
                guard levels != before, var known = progress[id] else { continue }
                var waiting = (known.waiting ?? []).intersection(levels)
                if let shown = usage[account.id], let window = shown[kind], window.isCurrent(now) {
                    let added = levels.filter { $0 <= window.rounded && !before.contains($0) }
                    if !added.isEmpty, known.isOver(window, kind, measured: shown.capturedAt) {
                        known = UsageProgress(reset: window.resetsAt, reached: 0, grewAt: window.resetsAt == nil ? shown.capturedAt : nil)
                        waiting = []
                    }
                    waiting.formUnion(added.filter { $0 > known.reached })
                }
                known.waiting = waiting.isEmpty ? nil : waiting
                progress[id] = known
            }
        }
    }

    /// How long to wait until the provider's tool is asked again. While a usage alarm can still ring, LimitBell looks more often.
    func interval(for account: Account, reported usage: UsageSnapshot?, in preferences: Preferences, now: Date) -> TimeInterval {
        let canRing = LimitKind.allCases.contains {
            usage?[$0] != nil && preferences.allowsUsageAlarms(account, $0)
                && spent(account, $0, now: now) != account[levels: $0].percentages
        }
        return canRing ? 300 : 600
    }

    mutating func forget(_ account: UUID) { for kind in LimitKind.allCases { progress[UsageAlarm.id(account, kind)] = nil } }
}
