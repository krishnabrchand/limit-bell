import AppKit
import Observation
import SwiftUI

/// What the panel shows for one limit.
struct LimitState {
    var usedPercentage: Double?
    var reset: Date?
    var isManual: Bool
    /// The last known reset time has passed and no newer report has arrived.
    var hasPassed: Bool
}

@Observable final class AppStore {
    static let staleAfter: TimeInterval = 30 * 60

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            save(preferences, key: "preferences")
            refresh()
            // The window shows the snooze length.
            if !ringing.isEmpty { showRinging() }
        }
    }
    private(set) var usage: [UUID: UsageSnapshot]
    /// Changes once a minute; drives the menu bar title.
    private(set) var minute = Date()
    /// The lists are saved apart from the preferences, so that no alarm is lost when LimitBell closes.
    private var alarms: ActiveAlarms {
        didSet {
            for (key, list) in Self.lists(alarms) where savedLists[key] != list {
                save(list, key: key)
                savedLists[key] = list
                pause.begin(uptime: ProcessInfo.processInfo.systemUptime)
            }
            if alarms.ringing != oldValue.ringing { showRinging() }
        }
    }
    var ringing: [PlannedAlarm] { alarms.ringing }
    var snoozed: [PlannedAlarm] { alarms.snoozed }
    var missed: [PlannedAlarm] { alarms.missed }
    private(set) var bridgeStatus: [UUID: StatusLineBridge.Status] = [:]
    /// The last problem of each account's source, in words for the user.
    private(set) var problems: [UUID: String] = [:]
    /// The copy of settings that could not be read, until the user has seen the message about it. Empty when it is not in a file.
    private(set) var keptSettings: String?
    /// The account that the settings window shows.
    var selectedAccount: UUID?

    let notifications = NotificationScheduler()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var savedLists: [String: [PlannedAlarm]] = [:]
    /// The alarms that rang when LimitBell closed, until they ring again.
    @ObservationIgnored private var unanswered: Set<String> = []
    @ObservationIgnored private var pause = AnswerPause()
    /// macOS shows no notification for an alarm that rings now, so the window shows it.
    @ObservationIgnored private var usesWindow = false
    @ObservationIgnored private var usageFileDates: [UUID: Date] = [:]
    /// When the tool was last asked for each login folder, and the ones being asked now.
    @ObservationIgnored private var asked: [URL: Date] = [:]
    @ObservationIgnored private var asking: Set<URL> = []
    /// Off while drawing snapshots, so that only sample data is used.
    @ObservationIgnored var areToolsEnabled = true
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private let ringer = Ringer()
    @ObservationIgnored let alarmWindow = AlarmWindow()

    @ObservationIgnored private let dataDirectory: URL

    init(defaults: UserDefaults = .standard, dataDirectory: URL = .applicationSupportDirectory.appending(path: "LimitBell")) {
        self.defaults = defaults
        self.dataDirectory = dataDirectory
        func load<T: Decodable>(_ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        let saved: Preferences? = load("preferences")
        if saved == nil, let unreadable = defaults.data(forKey: "preferences") {
            // The save below replaces them, so a copy comes first: in a file, or else under another key.
            do {
                defaults.set(try Preferences.keepUnreadable(unreadable, in: dataDirectory).path, forKey: "keptSettings")
            } catch {
                defaults.set(unreadable, forKey: "unreadablePreferences")
                defaults.set("", forKey: "keptSettings")
            }
        }
        keptSettings = defaults.string(forKey: "keptSettings")
        let preferences = saved ?? Preferences()
        self.preferences = preferences
        usage = load("usageByAccount") ?? [:]
        let wereRinging: [PlannedAlarm] = load("ringingAlarms") ?? []
        let alarms = ActiveAlarms(ringing: wereRinging, snoozed: load("snoozedAlarms") ?? [], missed: load("missedAlarms") ?? [])
        self.alarms = alarms
        savedLists = Self.lists(alarms).merging(["ringingAlarms": wereRinging]) { $1 }
        unanswered = Set(wereRinging.map(\.id))
        // Fixes the identity of the first account, which the alarms and saved usage refer to.
        save(preferences, key: "preferences")
    }

    func start() {
        notifications.onStop = { [weak self] in self?.stop($0) }
        notifications.onSnooze = { [weak self] in self?.snooze($0) }
        refreshBridgeStatus()
        // Keeps the scripts current after an app update.
        for account in preferences.accounts where bridgeStatus[account.id] == .connected {
            try? bridge(for: account)?.installScript()
        }
        // An alarm can be due right now. Then it matters if macOS has already shown a notification for it.
        Task { await notifications.updateStatus(); refresh() }
        let timer = Timer(timeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Hides the message. The copy itself stays.
    func dismissKeptSettings() {
        defaults.removeObject(forKey: "keptSettings")
        keptSettings = nil
    }

    // MARK: Accounts

    /// Stays valid for a view that is still on screen when its account is deleted.
    func binding(for account: Account) -> Binding<Account> {
        Binding { [weak self] in
            self?.preferences.accounts.first { $0.id == account.id } ?? account
        } set: { [weak self] new in
            guard let self, let i = preferences.accounts.firstIndex(where: { $0.id == account.id }) else { return }
            preferences.accounts[i] = new
        }
    }

    func addAccount(_ provider: Provider) {
        var account = Account(provider: provider)
        let others = preferences.accounts.filter { $0.provider == provider }.count
        if others > 0 { account.name = "Account \(others + 1)" }
        account.isAutomatic = provider.source != nil
        account.showsInMenuBar = preferences.accounts.isEmpty
        preferences.accounts.append(account)
        selectedAccount = account.id
        refreshBridgeStatus()
    }

    /// Restores the Claude Code settings of the account, then forgets everything about it.
    func removeAccount(_ account: Account) {
        guard disconnectIfNeeded(account) else { return }
        clearUsage(account)
        problems[account.id] = nil
        bridgeStatus[account.id] = nil
        preferences.accounts.removeAll { $0.id == account.id }
        if selectedAccount == account.id { selectedAccount = preferences.accounts.first?.id }
    }

    /// Another folder is another login, so the old numbers go.
    func setFolder(_ folder: String?, for account: Account) {
        guard folder != account.folder, disconnectIfNeeded(account) else { return }
        clearUsage(account)
        problems[account.id] = nil
        binding(for: account).wrappedValue.folder = folder
        refreshBridgeStatus()
        refresh()
    }

    private func disconnectIfNeeded(_ account: Account) -> Bool {
        if bridgeStatus[account.id] == .connected { setConnected(false, account) }
        return bridgeStatus[account.id] != .connected
    }

    // MARK: Limits

    func state(_ account: Account, _ kind: LimitKind, now: Date) -> LimitState {
        let window = account.activeSource == nil ? nil : usage[account.id]?[kind]
        let isCurrent = window.map { $0.resetsAt.map { $0 > now } ?? true } ?? false
        let isManual = account.manual.isEnabled(kind)
        let reset = isManual ? account.manual.reset(kind, now: now, calendar: .current) : window?.resetsAt
        return LimitState(usedPercentage: isCurrent ? window?.usedPercentage : nil, reset: reset,
                          isManual: isManual, hasPassed: reset.map { $0 <= now } ?? false)
    }

    /// The limits to show. None for an account that shares the login of another one.
    func kinds(_ account: Account) -> [LimitKind] {
        guard preferences.accountSharingFolder(with: account) == nil else { return [] }
        return account.kinds(reported: usage[account.id])
    }

    func isStale(_ account: Account, now: Date) -> Bool {
        guard account.activeSource != nil, let usage = usage[account.id] else { return false }
        return now.timeIntervalSince(usage.capturedAt) > Self.staleAfter
    }

    var menuBarText: String? {
        let shown = preferences.accounts.filter { $0.showsInMenuBar && !kinds($0).isEmpty }
        let texts: [String] = shown.compactMap { account in
            guard let kind = kinds(account).first else { return nil }
            let state = state(account, kind, now: minute)
            let percent = state.usedPercentage.map(Format.percent)
            let time = state.reset.flatMap { $0 > minute ? Format.countdown(to: $0, from: minute) : nil }
            let parts: [String?] = switch preferences.menuBarStyle {
            case .percent: [percent]
            case .countdown: [time]
            case .both: [percent, time]
            case .icon: []
            }
            let text = parts.compactMap { $0 }.joined(separator: " · ")
            if text.isEmpty { return nil }
            return shown.count > 1 ? "\(account.shortTitle) \(text)" : text
        }
        return texts.isEmpty ? nil : texts.joined(separator: "   ")
    }

    func clearUsage(_ account: Account) {
        usage[account.id] = nil
        save(usage, key: "usageByAccount")
        if let bridge = bridge(for: account) { try? FileManager.default.removeItem(at: bridge.usageURL) }
        usageFileDates[account.id] = nil
        if let folder = account.folderURL { asked[folder] = nil }
    }

    // MARK: Refresh and alarms

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        // Due alarms go first: planning again drops everything in the past.
        var due: [PlannedAlarm] = []
        change {
            $0.keepOnly(owners: preferences.customAlarms.map(\.id) + preferences.accounts.map(\.id))
            due = $0.takeDue(now: now)
        }
        for alarm in due { fire(alarm, now: now) }
        expireOneTimeAlarms(now: now)
        for account in preferences.accounts {
            switch account.activeSource {
            case .claudeTool:
                loadStatusLineUsage(account)
                askTool(account, now: now)
            case .codexTool: askTool(account, now: now)
            case nil: break
            }
        }
        replan(now: now)
        if !Calendar.current.isDate(now, equalTo: minute, toGranularity: .minute) { minute = now }
    }

    private func loadStatusLineUsage(_ account: Account) {
        guard let path = bridge(for: account)?.usageURL.path,
              let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              modified != usageFileDates[account.id],
              let data = FileManager.default.contents(atPath: path) else { return }
        usageFileDates[account.id] = modified
        guard let new = UsageSnapshot.parse(data) else { return }
        setUsage(usage[account.id]?.merging(new) ?? new, account.id)
    }

    /// Asks the provider's tool every 10 minutes, and soon after a reset. Accounts in the same folder share the answer.
    private func askTool(_ account: Account, now: Date, minimumAge: TimeInterval = 600) {
        guard areToolsEnabled, let source = account.activeSource, let folder = account.folderURL, !asking.contains(folder) else { return }
        let hasPassed = LimitKind.allCases.contains { kind in usage[account.id]?[kind]?.resetsAt.map { $0 <= now } ?? false }
        let isNew = usage[account.id] == nil && problems[account.id] == nil
        let wait = isNew ? 10 : hasPassed ? min(60, minimumAge) : minimumAge
        if let last = asked[folder], now.timeIntervalSince(last) < wait { return }
        asked[folder] = now
        asking.insert(folder)
        Task {
            var answer: UsageSnapshot?
            var problem: String?
            do { answer = try await read(source, account, folder) } catch { problem = error.localizedDescription }
            asking.remove(folder)
            for account in preferences.accounts where account.activeSource == source && account.folderURL == folder {
                problems[account.id] = problem
                if let answer { setUsage(answer, account.id) }
            }
            refresh()
        }
    }

    private func read(_ source: Provider.Source, _ account: Account, _ folder: URL) async throws -> UsageSnapshot {
        if let problem = Account.folderProblem(folder) { throw ReadFailure(errorDescription: problem) }
        switch source {
        case .claudeTool:
            guard let tool = ClaudeReader.findTool() else {
                throw ReadFailure(errorDescription: "Claude Code was not found on this Mac. Install it and sign in, or set the times yourself.")
            }
            let isDefault = folder == Account(provider: .claude).folderURL
            return try await ClaudeReader.read(tool: tool, configDirectory: isDefault ? nil : folder,
                                               workDirectory: dataDirectory.appending(path: "work"))
        case .codexTool:
            guard let tool = CodexReader.findTool() else {
                throw ReadFailure(errorDescription: "Codex was not found on this Mac. Install Codex or the ChatGPT app, or set the times yourself.")
            }
            return try await CodexReader.read(tool: tool, home: folder)
        }
    }

    /// For the moment the user opens the panel.
    func refreshNow() {
        refreshBridgeStatus()
        for account in preferences.accounts { askTool(account, now: Date(), minimumAge: 60) }
        refresh()
    }

    private func setUsage(_ new: UsageSnapshot, _ id: UUID) {
        guard usage[id] != new else { return }
        usage[id] = new
        minute = Date()
        save(usage, key: "usageByAccount")
    }

    #if DEBUG
    func setSampleUsage(_ new: UsageSnapshot, _ id: UUID) { setUsage(new, id) }
    #endif

    private func replan(now: Date) {
        let new = AlarmPlanner.plan(accounts: preferences.accounts, reset: { self.kinds($0).contains($1) ? self.state($0, $1, now: now).reset : nil },
                                    custom: preferences.customAlarms, now: now, calendar: .current)
        change { $0.replan(new) }
        notifications.sync(alarms.plan, soundName: preferences.soundName, now: now)
    }

    /// Most checks change nothing. Then the views and the saved data stay as they are.
    private func change(_ body: (inout ActiveAlarms) -> Void) {
        var new = alarms
        body(&new)
        if new != alarms { alarms = new }
    }

    private static func lists(_ alarms: ActiveAlarms) -> [String: [PlannedAlarm]] {
        ["ringingAlarms": alarms.ringing, "snoozedAlarms": alarms.snoozed, "missedAlarms": alarms.missed]
    }

    private func fire(_ alarm: PlannedAlarm, now: Date) {
        let useWindow = unanswered.remove(alarm.id) != nil || !notifications.isAuthorized
        // Otherwise the notification alone is enough.
        guard preferences.ringUntilStopped || useWindow else { return }
        // After a long sleep, or a long time closed, the panel only tells the user about it.
        guard now.timeIntervalSince(alarm.fireDate) < 3600 else { return change { $0.miss(alarm) } }
        usesWindow = useWindow || (usesWindow && !ringing.isEmpty)
        change { $0.ring(alarm) }
        if preferences.ringUntilStopped {
            ringer.start(soundName: preferences.soundName)
        } else {
            ringer.playOnce(soundName: preferences.soundName)
        }
    }

    private func expireOneTimeAlarms(now: Date) {
        guard preferences.customAlarms.contains(where: { $0.isEnabled && $0.repeats == .never && $0.date <= now }) else { return }
        for i in preferences.customAlarms.indices
        where preferences.customAlarms[i].repeats == .never && preferences.customAlarms[i].date <= now {
            preferences.customAlarms[i].isEnabled = false
        }
    }

    /// Keeps the sound and the window in step with the alarms that ring.
    private func showRinging() {
        guard let first = ringing.first else {
            ringer.stop()
            alarmWindow.close()
            return
        }
        guard usesWindow else { return }
        alarmWindow.show(first, waiting: ringing.count - 1, snoozeMinutes: preferences.snoozeMinutes) { [weak self] in
            self?.answer { self?.stop(first) }
        } onSnooze: { [weak self] in
            self?.answer { self?.snooze(first) }
        }
    }

    /// For every button that answers an alarm, in the window and in the panel.
    func answer(_ action: () -> Void) {
        let isRepeatedKey = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
        if pause.allowsAnswer(uptime: ProcessInfo.processInfo.systemUptime, isRepeatedKey: isRepeatedKey) { action() }
    }

    /// Stops only this alarm. The others keep ringing.
    func stop(_ alarm: PlannedAlarm) {
        change { $0.stop(alarm, now: .now) }
        refresh()
    }

    /// Silences only this alarm now, and rings it again after the length from the settings.
    func snooze(_ alarm: PlannedAlarm) {
        let now = Date()
        change { $0.snooze(alarm, until: now + Double(preferences.snoozeMinutes * 60), now: now) }
        refresh()
    }

    func cancelSnooze(_ alarm: PlannedAlarm) {
        change { $0.cancelSnooze(alarm) }
        refresh()
    }

    func dismissMissed(_ alarm: PlannedAlarm) { change { $0.dismissMissed(alarm) } }

    func previewSound() { ringer.playOnce(soundName: preferences.soundName) }

    // MARK: Claude Code connection

    func bridge(for account: Account) -> StatusLineBridge? {
        guard account.provider.source == .claudeTool, let folder = account.folderURL else { return nil }
        // The default folder keeps the place it had in version 1, so that an existing connection stays valid.
        let data = account.folder == nil ? dataDirectory : dataDirectory.appending(path: "accounts/\(account.id.uuidString)")
        return StatusLineBridge(claudeDirectory: folder, dataDirectory: data)
    }

    func refreshBridgeStatus() {
        for account in preferences.accounts { bridgeStatus[account.id] = bridge(for: account)?.status }
    }

    func setConnected(_ connect: Bool, _ account: Account) {
        guard let bridge = bridge(for: account) else { return }
        problems[account.id] = connect ? account.folderURL.flatMap(Account.folderProblem) : nil
        guard problems[account.id] == nil else { return }
        do {
            if connect { try bridge.connect() } else { try bridge.disconnect() }
        } catch {
            problems[account.id] = error.localizedDescription
        }
        refreshBridgeStatus()
    }

    private func save(_ value: some Encodable, key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}

/// Plays the alarm sound once, or again and again until stopped.
final class Ringer {
    static let sounds: [String] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
        return files.filter { $0.hasSuffix(".aiff") }.map { String($0.dropLast(5)) }.sorted()
    }()

    private var sound: NSSound?
    private var timer: Timer?

    func playOnce(soundName: String) {
        sound?.stop()
        sound = NSSound(named: soundName)
        if sound?.play() != true { NSSound.beep() }
    }

    func start(soundName: String) {
        stop()
        playOnce(soundName: soundName)
        let timer = Timer(timeInterval: 2.5, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.playOnce(soundName: soundName) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sound?.stop()
    }
}
