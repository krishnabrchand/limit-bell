import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case chatGPT, codex, claude, gemini
    var id: String { rawValue }

    var title: String {
        switch self {
        case .chatGPT: "ChatGPT"
        case .codex: "Codex"
        case .claude: "Claude"
        case .gemini: "Gemini"
        }
    }

    enum Source { case claudeTool, codexTool }
    /// Where usage can be read automatically; nil when the provider has no permitted way.
    var source: Source? {
        switch self {
        case .claude: .claudeTool
        // ChatGPT and Codex share one allowance on Plus, Pro and Business plans.
        case .codex, .chatGPT: .codexTool
        case .gemini: nil
        }
    }

    var defaultFolder: String? {
        switch source {
        case .claudeTool: "~/.claude"
        case .codexTool: "~/.codex"
        case nil: nil
        }
    }
}

/// Set by the user when the plan does not have both limits.
enum PlanLimits: String, Codable { case weeklyOnly, noLimits }

/// One plan or login at a provider, with its own times and alarms.
struct Account: Codable, Equatable, Identifiable {
    var id = UUID()
    var provider: Provider
    var name = ""
    /// The folder with this account's Claude Code or Codex login; nil is the default folder.
    var folder: String?
    var isAutomatic = true
    /// nil: the limits that the provider reports, or both when the user sets the times.
    var limits: PlanLimits?
    var showsInMenuBar = false
    var manual = ManualTimes()
    var fiveHourAlarm = ResetAlarm()
    var weeklyAlarm = ResetAlarm()
    /// The usage alarms. Optional, because accounts saved by older versions do not have them.
    var fiveHourLevels: UsageLevels?
    var weeklyLevels: UsageLevels?

    /// "Claude" or "Claude – Work"
    var title: String { name.isEmpty ? provider.title : "\(provider.title) – \(name)" }
    var shortTitle: String { name.isEmpty ? provider.title : name }

    /// The source in use now; nil means the user sets the times.
    var activeSource: Provider.Source? { isAutomatic && limits != .noLimits ? provider.source : nil }

    /// True if LimitBell gets the numbers of this limit by itself. Then the reported reset counts, and never a time set by hand.
    /// `known` are the limits that have ever had numbers. So a failed reading, a period that has not started, a reset that has just
    /// passed, or a report without this limit changes nothing. Only the user ends it: by turning the automatic reading off, or by
    /// clearing the saved numbers.
    func isReported(_ kind: LimitKind, in usage: UsageSnapshot?, known: Set<LimitKind> = []) -> Bool {
        guard activeSource != nil, let usage else { return false }
        return usage[kind] != nil || known.contains(kind)
    }

    func state(_ kind: LimitKind, reported usage: UsageSnapshot?, known: Set<LimitKind> = [], now: Date, calendar: Calendar) -> LimitState {
        let window = activeSource == nil ? nil : usage?[kind]
        let isManual = manual.isEnabled(kind) && !isReported(kind, in: usage, known: known)
        let reset = isManual ? manual.reset(kind, now: now, calendar: calendar) : window?.resetsAt
        return LimitState(usedPercentage: window.flatMap { $0.isCurrent(now) ? $0.usedPercentage : nil }, reset: reset,
                          isManual: isManual, hasPassed: reset.map { $0 <= now } ?? false)
    }

    /// The limits to show and to ring for. Empty when the plan has none.
    func kinds(reported usage: UsageSnapshot?, known: Set<LimitKind> = []) -> [LimitKind] {
        switch limits {
        case .noLimits: return []
        case .weeklyOnly: return [.weekly]
        case nil:
            guard activeSource != nil, let usage else { return LimitKind.allCases }
            return LimitKind.allCases.filter { usage[$0] != nil || (manual.isEnabled($0) && !isReported($0, in: usage, known: known)) }
        }
    }

    var folderURL: URL? {
        guard let path = folder ?? provider.defaultFolder else { return nil }
        return URL(filePath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    /// The data folder of a desktop app looks like a login folder, but its login cannot be read.
    /// The ChatGPT app has such a folder too, but it uses the same login folder as the Codex tool.
    func problem(of folder: URL) -> String? {
        let isDesktopApp = ["Local Storage", "GPUCache"].allSatisfy {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
        }
        guard isDesktopApp, let usual = provider.defaultFolder else { return nil }
        return "“\(folder.lastPathComponent)” is the data folder of a desktop app. LimitBell cannot read a login there. The right folder is \(usual)" + (provider == .claude
            ? ", the login of Claude Code. The Claude app alone is not enough." : ", also if you use only the ChatGPT app.")
    }

    subscript(alarm kind: LimitKind) -> ResetAlarm {
        get { kind == .fiveHour ? fiveHourAlarm : weeklyAlarm }
        set { if kind == .fiveHour { fiveHourAlarm = newValue } else { weeklyAlarm = newValue } }
    }
}

/// What the panel shows for one limit, and the reset that its alarm rings for.
struct LimitState: Equatable {
    var usedPercentage: Double?
    var reset: Date?
    /// The user has set this reset by hand.
    var isManual: Bool
    /// The last known reset time has passed and no newer report has arrived.
    var hasPassed: Bool
}

enum MenuBarStyle: String, Codable, CaseIterable, Identifiable {
    case percent, countdown, both, icon
    var id: String { rawValue }
    var title: String {
        switch self {
        case .percent: "Usage"
        case .countdown: "Time until reset"
        case .both: "Usage and time"
        case .icon: "Icon only"
        }
    }
}

struct Preferences: Codable, Equatable {
    var accounts = [Account(provider: .claude, showsInMenuBar: true)]
    var customAlarms: [CustomAlarm] = []
    var soundName = "Glass"
    var ringUntilStopped = false
    var snoozeMinutes = 10
    var menuBarStyle = MenuBarStyle.percent
    /// These count only while the tasks of a tool are connected.
    var eachTaskNotice = TaskNotice.off
    var allTasksNotice = TaskNotice.alarm
    var waitingNotice = TaskNotice.off
    /// Shorter work counts for none of them.
    var taskMinutes = 2

    static let taskMinutesRange = 0...300
    static let snoozeRange = 1...300

    init() {}

    private enum OldKeys: String, CodingKey { case manual, fiveHourAlarm, weeklyAlarm }

    /// Version 1 had one Claude account, with its times and alarms at the top level.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        customAlarms = try c.decodeIfPresent([CustomAlarm].self, forKey: .customAlarms) ?? []
        // A bad value in one of these simple settings must not cost the accounts and alarms.
        if let name = try? c.decode(String.self, forKey: .soundName) { soundName = name }
        if let rings = try? c.decode(Bool.self, forKey: .ringUntilStopped) { ringUntilStopped = rings }
        if let style = try? c.decode(MenuBarStyle.self, forKey: .menuBarStyle) { menuBarStyle = style }
        if let notice = try? c.decode(TaskNotice.self, forKey: .eachTaskNotice) { eachTaskNotice = notice }
        if let notice = try? c.decode(TaskNotice.self, forKey: .allTasksNotice) { allTasksNotice = notice }
        if let notice = try? c.decode(TaskNotice.self, forKey: .waitingNotice) { waitingNotice = notice }
        if let minutes = try? c.decode(Int.self, forKey: .taskMinutes) {
            taskMinutes = min(max(minutes, Self.taskMinutesRange.lowerBound), Self.taskMinutesRange.upperBound)
        }
        if let minutes = try? c.decode(Int.self, forKey: .snoozeMinutes) {
            snoozeMinutes = min(max(minutes, Self.snoozeRange.lowerBound), Self.snoozeRange.upperBound)
        }
        if let accounts = try c.decodeIfPresent([Account].self, forKey: .accounts) {
            self.accounts = accounts
        } else {
            let old = try decoder.container(keyedBy: OldKeys.self)
            accounts[0].manual = try old.decodeIfPresent(ManualTimes.self, forKey: .manual) ?? ManualTimes()
            accounts[0].fiveHourAlarm = try old.decodeIfPresent(ResetAlarm.self, forKey: .fiveHourAlarm) ?? ResetAlarm()
            accounts[0].weeklyAlarm = try old.decodeIfPresent(ResetAlarm.self, forKey: .weeklyAlarm) ?? ResetAlarm()
        }
    }

    /// Keeps settings that this version cannot read in a file, because new settings are about to replace them.
    @discardableResult static func keepUnreadable(_ data: Data, in folder: URL, now: Date = .now) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "unreadable-settings-\(Format.fileStamp(now))"
        var file = folder.appending(path: "\(name).json")
        var n = 1
        while fm.fileExists(atPath: file.path) {
            n += 1
            file = folder.appending(path: "\(name)-\(n).json")
        }
        try data.write(to: file, options: .withoutOverwriting)
        return file
    }

    /// The earlier account of the same provider that already uses this login folder.
    /// The numbers belong to that one; showing them twice would be wrong.
    func accountSharingFolder(with account: Account) -> Account? {
        guard account.activeSource != nil, let index = accounts.firstIndex(where: { $0.id == account.id }) else { return nil }
        return accounts[..<index].first {
            $0.provider == account.provider && $0.activeSource != nil && $0.folderURL == account.folderURL
        }
    }
}
