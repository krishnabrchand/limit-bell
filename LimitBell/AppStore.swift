import AppKit
import Observation
import ServiceManagement

@Observable final class AppStore {
    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            save(preferences, key: "preferences")
            watch.levelsChanged(from: oldValue, to: preferences, shown: usage, now: .now)
            refresh()
            // The window shows the snooze length.
            if !ringing.isEmpty { showRinging() }
        }
    }
    private(set) var usage: [UUID: UsageSnapshot]
    /// How far the usage has come, for the usage alarms. Saved, so that no level rings twice after a restart.
    private var watch: UsageWatch { didSet { if watch != oldValue { save(watch, key: "usageProgress") } } }
    /// Changes once a minute; drives the menu bar title.
    private(set) var minute = Date()
    /// The lists are saved apart from the preferences, so that no alarm is lost when LimitBell closes.
    private var alarms: ActiveAlarms {
        didSet {
            for (key, list) in Self.lists(alarms) where savedLists[key] != list {
                save(list, key: key)
                savedLists[key] = list
            }
            pause.place(alarms.rows, uptime: ProcessInfo.processInfo.systemUptime)
            if alarms.ringing != oldValue.ringing { showRinging() }
        }
    }
    var ringing: [PlannedAlarm] { alarms.ringing }
    /// What the menu bar shows while an alarm rings.
    var ringingTitle: String? { alarms.menuBarTitle }
    var snoozed: [PlannedAlarm] { alarms.snoozed }
    var missed: [PlannedAlarm] { alarms.missed }
    private(set) var bridgeStatus: [UUID: ToolSettingsFile.Connection] = [:]
    /// Whether the tools tell LimitBell about their tasks, for each login folder.
    private(set) var taskStatus: [TaskHooks: ToolSettingsFile.Connection] = [:]
    private(set) var taskProblem: TaskProblem?
    private(set) var runningTasks: [TaskTool: Int] = [:]
    /// Codex runs new hooks only after the user has allowed it. LimitBell knows about that when the first event arrives.
    private(set) var hasSeenCodexTask: Bool { didSet { defaults.set(hasSeenCodexTask, forKey: "hasSeenCodexTask") } }
    /// The last ones that are done, the newest first, for the panel.
    private(set) var finishedTasks: [FinishedTask] { didSet { if finishedTasks != oldValue { save(finishedTasks, key: "finishedTasks") } } }
    /// The last problem of each account's source, in words for the user.
    private(set) var problems: [UUID: String] = [:]
    /// The accounts that nobody is signed in to, with the command for Terminal. Each has a problem too.
    private(set) var signedOut: [UUID: String] = [:]
    /// The one that waits for the browser now, or the last one if it failed.
    private(set) var signIn: SignInState?
    /// The copy of settings that could not be read, until the user has seen the message about it. Empty when it is not in a file.
    private(set) var keptSettings: String?
    /// Why macOS does not open LimitBell at login.
    private(set) var loginProblem: String?
    /// The account that the settings window shows.
    /// Whoever selects an account wants to see its page.
    var selectedAccount: UUID? { didSet { settingsPage = 0 } }
    /// The page of the settings that the user has seen last.
    private(set) var settingsPage = 0

    let notifications = NotificationScheduler()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var savedLists: [String: [PlannedAlarm]] = [:]
    /// The alarms that rang when LimitBell closed, until they ring again.
    @ObservationIgnored private var unanswered: Set<String> = []
    @ObservationIgnored private var taskWatch = TaskWatch(now: .now)
    /// As they were at the last check.
    @ObservationIgnored private var sessions: [TaskSession] = []
    /// The usage alarms, and those for tasks, that start to ring at the end of this check.
    @ObservationIgnored private var reached: [PlannedAlarm] = []
    @ObservationIgnored private var pause: AnswerPause
    /// macOS shows no notification for an alarm that rings now, so the window shows it.
    @ObservationIgnored private var usesWindow = false
    @ObservationIgnored private var usageFileDates: [UUID: Date] = [:]
    /// For each login folder.
    @ObservationIgnored private var schedules: [URL: ToolSchedule] = [:]
    /// Off while drawing snapshots, so that only sample data is used.
    @ObservationIgnored var areToolsEnabled = true
    private struct SignInRun {
        var account: UUID, folder: URL
        /// LimitBell has made the folder for this sign-in. It goes again if nobody signs in.
        var isNew: Bool
        /// Another account takes the place of the one in this folder.
        var replaces: Bool
        var run: SignIn
    }
    @ObservationIgnored private var signInRun: SignInRun?
    /// Where the tools are. The checks use stand-ins.
    @ObservationIgnored var signInSetup = SignIn.Setup()
    @ObservationIgnored var pasteboard = NSPasteboard.general
    @ObservationIgnored private let clock = Clock()
    @ObservationIgnored private let files = FileWatch()
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private let ringer = Ringer()
    @ObservationIgnored let alarmWindow = AlarmWindow()
    @ObservationIgnored let banner = BannerWindow()
    /// The single tasks of the last banner.
    @ObservationIgnored private var bannerTasks: (tasks: [FinishedTask], date: Date) = ([], .distantPast)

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
        let usage: [UUID: UsageSnapshot] = load("usageByAccount") ?? [:]
        self.usage = usage
        var watch: UsageWatch = load("usageProgress") ?? UsageWatch()
        watch.begin(with: usage)
        self.watch = watch
        let wereRinging: [PlannedAlarm] = load("ringingAlarms") ?? []
        let alarms = ActiveAlarms(ringing: wereRinging, snoozed: load("snoozedAlarms") ?? [], missed: load("missedAlarms") ?? [])
        self.alarms = alarms
        pause = AnswerPause(rows: alarms.rows)
        savedLists = Self.lists(alarms).merging(["ringingAlarms": wereRinging]) { $1 }
        unanswered = Set(wereRinging.map(\.id))
        finishedTasks = load("finishedTasks") ?? []
        hasSeenCodexTask = defaults.bool(forKey: "hasSeenCodexTask")
        banner.alarmFrame = { [alarmWindow] in alarmWindow.frame }
        // Fixes the identity of the first account, which the alarms and saved usage refer to.
        save(preferences, key: "preferences")
        save(watch, key: "usageProgress")
    }

    func start() {
        notifications.onStop = { [weak self] in self?.stop($0) }
        notifications.onSnooze = { [weak self] in self?.snooze($0) }
        refreshBridgeStatus()
        // Keeps the scripts current after an app update.
        for account in preferences.accounts where bridgeStatus[account.id] == .connected {
            try? bridge(for: account)?.installScript()
        }
        for (hooks, status) in taskStatus where status == .connected { try? hooks.installScript() }
        // An alarm can be due right now. Then it matters if macOS has already shown a notification for it.
        Task { await notifications.updateStatus(); refresh() }
        clock.start { [weak self] in self?.refresh() } onWake: { [weak self] in self?.refreshNow() }
        files.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    /// Hides the message. The copy itself stays.
    func dismissKeptSettings() {
        defaults.removeObject(forKey: "keptSettings")
        keptSettings = nil
    }

    // MARK: Accounts

    /// Does nothing if the account is gone in the meantime.
    func change(_ account: Account, _ body: (inout Account) -> Void) {
        guard let i = preferences.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        body(&preferences.accounts[i])
    }

    func change(_ alarm: CustomAlarm, _ body: (inout CustomAlarm) -> Void) {
        guard let i = preferences.customAlarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        body(&preferences.customAlarms[i])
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
        forgetSignIn(account)
        clearUsage(account)
        setProblem(nil, account.id)
        bridgeStatus[account.id] = nil
        preferences.accounts.removeAll { $0.id == account.id }
        if selectedAccount == account.id { selectedAccount = preferences.accounts.first?.id }
        disconnectUnusedTasks()
    }

    /// Another folder is another login, so the old numbers go.
    func setFolder(_ folder: String?, for account: Account) {
        guard folder != account.folder, disconnectIfNeeded(account) else { return }
        forgetSignIn(account)
        clearUsage(account)
        setProblem(nil, account.id)
        change(account) { $0.folder = folder }
        disconnectUnusedTasks()
        refresh()
    }

    private func disconnectIfNeeded(_ account: Account) -> Bool {
        // Accounts in the usual folder share one connection, and the other one still needs it.
        if account.folder == nil, preferences.accounts.contains(where: { $0.id != account.id && $0.provider == account.provider && $0.folder == nil }) { return true }
        if bridgeStatus[account.id] == .connected { setConnected(false, account) }
        return bridgeStatus[account.id] != .connected
    }

    private func setProblem(_ text: String?, _ id: UUID, signIn command: String? = nil) { (problems[id], signedOut[id]) = (text, command) }

    // MARK: Sign-in

    /// Runs the sign-in of the provider's tool for the folder of this account. If another account already uses it, LimitBell makes a new folder.
    /// `replaces`: the user knows that another account can take the place of the one in this folder.
    func signIn(_ account: Account, replaces: Bool = false) {
        guard signInRun == nil, let source = account.provider.source, var folder = account.folderURL else { return }
        let isShared = preferences.accountSharingFolder(with: account) != nil, isSignedOut = signedOut[account.id] != nil
        guard isShared || isSignedOut || replaces else { return }
        do {
            if isShared {
                guard let free = preferences.newFolder(for: account) else { return }
                folder = URL(filePath: (free as NSString).expandingTildeInPath).standardizedFileURL
                // Fails if the folder is there after all, so this is really a new one.
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            } else {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        } catch { return signIn = SignInState(account: account.id, problem: error.localizedDescription) }
        signIn = SignInState(account: account.id)
        let run = SignIn(source, folder: folder, dataDirectory: dataDirectory, setup: signInSetup) { [weak self] in
            self?.signIn?.hasLink = true
        } onEnd: { [weak self] in
            self?.signInEnded($0)
        }
        signInRun = SignInRun(account: account.id, folder: folder, isNew: isShared, replaces: !isSignedOut, run: run)
    }

    private func signInEnded(_ end: SignIn.End) {
        guard let run = signInRun else { return }
        let hasWorked = leaveSignIn(end == .done)
        if !hasWorked, case .failed(let problem, let command) = end {
            signIn = SignInState(account: run.account, problem: problem, command: command)
        } else {
            signIn = nil
        }
        askAgain(run.folder)
    }

    /// Keeps a login that has worked, also if the user was faster than the tool. True if there is one.
    @discardableResult private func leaveSignIn(_ hasWorked: Bool) -> Bool {
        guard let run = signInRun else { return false }
        signInRun = nil
        // If in doubt, the folder stays: one too many is better than a lost login.
        guard hasWorked || run.isNew && SignIn.hasLogin(in: run.folder) else {
            if run.isNew { try? FileManager.default.removeItem(at: run.folder) }
            return false
        }
        // LimitBell can be quitting, so this only saves.
        isRefreshing = true
        defer { isRefreshing = false }
        for account in preferences.accounts where run.isNew ? account.id == run.account : account.folderURL == run.folder {
            if run.isNew { _ = disconnectIfNeeded(account) }
            // The next numbers belong to another account.
            if run.isNew || run.replaces { clearUsage(account) }
            setProblem(nil, account.id)
            if run.isNew { change(account) { $0.folder = (run.folder.path as NSString).abbreviatingWithTildeInPath } }
        }
        if run.isNew { disconnectUnusedTasks() }
        return true
    }

    /// The login can be another one than before, also after a sign-in that failed.
    private func askAgain(_ folder: URL) {
        schedules[folder]?.startAgain()
        refresh()
    }

    func cancelSignIn() {
        guard let run = signInRun else { return }
        endSignIn()
        signIn = nil
        askAgain(run.folder)
    }

    /// For a plan without limits, such as a free one. Nobody has to sign in for it.
    func setNoLimits(_ account: Account) {
        if signIn?.account == account.id {
            endSignIn()
            signIn = nil
        }
        change(account) { $0.limits = .noLimits }
    }

    /// When LimitBell quits. No program stays behind, and no new folder without a login.
    func endSignIn() {
        if let run = signInRun { leaveSignIn(run.run.stop()) }
    }

    /// For another browser or a private window.
    func copySignInLink() {
        guard let link = signInRun?.run.link else { return }
        pasteboard.clearContents()
        pasteboard.setString(link.absoluteString, forType: .string)
        // Apps that keep a history of the clipboard leave it out.
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        signIn?.isCopied = true
    }

    private func forgetSignIn(_ account: Account) {
        guard signIn?.account == account.id else { return }
        cancelSignIn()
        signIn = nil
    }

    // MARK: Limits

    func state(_ account: Account, _ kind: LimitKind, now: Date) -> LimitState {
        account.state(kind, reported: usage[account.id], known: watch.known(account.id), now: now, calendar: .current)
    }

    /// The user can set the reset only for a limit without real numbers.
    func canAdjust(_ account: Account, _ kind: LimitKind) -> Bool {
        !account.isReported(kind, in: usage[account.id], known: watch.known(account.id))
    }

    /// The limits to show. None for an account that shares the login of another one.
    func kinds(_ account: Account) -> [LimitKind] {
        guard preferences.accountSharingFolder(with: account) == nil else { return [] }
        return account.kinds(reported: usage[account.id], known: watch.known(account.id))
    }

    func isStale(_ account: Account, now: Date) -> Bool {
        guard account.activeSource != nil, let usage = usage[account.id] else { return false }
        return usage.isStale(now)
    }

    /// Only for a limit that LimitBell has numbers for. Levels that are already there can always be removed.
    func showsUsageAlarms(_ account: Account, _ kind: LimitKind) -> Bool {
        preferences.allowsUsageAlarms(account, kind) && (usage[account.id]?[kind] != nil || !account[levels: kind].percentages.isEmpty)
    }

    /// The levels that wait for the next period.
    func spentLevels(_ account: Account, _ kind: LimitKind, now: Date) -> [Int] { watch.spent(account, kind, now: now) }

    /// The highest number of this period.
    func reached(_ account: Account, _ kind: LimitKind, now: Date) -> Int { watch.reached(account, kind, now: now) }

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

    /// The next numbers can be from another login. So the usage alarms start again too: none rings or waits any more, and only
    /// the chosen levels stay.
    func clearUsage(_ account: Account) {
        usage[account.id] = nil
        save(usage, key: "usageByAccount")
        watch.forget(account.id)
        change { $0.drop { UsageAlarm.belongs($0, to: account.id) } }
        if let bridge = bridge(for: account) { try? FileManager.default.removeItem(at: bridge.usageURL) }
        usageFileDates[account.id] = nil
        if let folder = account.folderURL { schedules[folder]?.startAgain() }
    }

    // MARK: Refresh and alarms

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        checkTasks(now: now)
        // Due alarms go first: planning again drops everything in the past.
        var due: [PlannedAlarm] = []
        change {
            $0.keepOnly(owners: preferences.customAlarms.map(\.id) + preferences.accounts.map(\.id))
            $0.drop { !preferences.wants($0) }
            due = $0.takeDue(now: now)
        }
        for alarm in due { fire(alarm, now: now) }
        unanswered = []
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
        // After the plan has gone to macOS, because a new plan can remove notifications that are not shown yet.
        for alarm in reached { ring(alarm, now: now) }
        reached = []
        if !Calendar.current.isDate(now, equalTo: minute, toGranularity: .minute) { minute = now }
        waitForNext(after: now)
    }

    /// Nothing happens between the files that change and these moments. The next minute is one of them, so a mistake lasts a minute at most.
    private func waitForNext(after now: Date) {
        let folders = Set(preferences.accounts.filter { $0.activeSource != nil }.compactMap(\.folderURL))
        var moments = [Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)]
        moments += alarms.plan.map(\.fireDate) + alarms.ringing.compactMap(\.expires)
        moments += folders.compactMap { schedules[$0]?.next } + [taskWatch.nextCheck(sessions, after: now)].compactMap(\.self)
        clock.wait(until: moments.filter { $0 > now }.min()!)
        files.watch(preferences.accounts.filter { bridgeStatus[$0.id] == .connected }.compactMap { bridge(for: $0)?.dataDirectory } + eventFolders,
                    processes: Set(runningTasks.isEmpty ? [] : sessions.flatMap { [$0] + $0.agents }.flatMap(\.events.values).map(\.process)))
    }

    private func loadStatusLineUsage(_ account: Account) {
        guard let path = bridge(for: account)?.usageURL.path,
              let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              modified != usageFileDates[account.id],
              let data = FileManager.default.contents(atPath: path) else { return }
        usageFileDates[account.id] = modified
        guard let new = UsageSnapshot.parse(data) else { return }
        setUsage(usage[account.id]?.merging(new) ?? new, account.id, report: new)
    }

    /// Asks the provider's tool once a minute, and less often while it fails. Accounts in the same folder share the answer.
    private func askTool(_ account: Account, now: Date, soon: Bool = false) {
        guard areToolsEnabled, let source = account.activeSource, let folder = account.folderURL else { return }
        let isNew = usage[account.id] == nil && problems[account.id] == nil
        guard schedules[folder, default: ToolSchedule()].isDue(now, soon: soon || isNew) else { return }
        schedules[folder, default: ToolSchedule()].begin(now)
        Task {
            var answer: UsageSnapshot?
            var problem: String?, command: String?
            do { answer = try await read(source, account, folder) } catch {
                problem = error.localizedDescription
                if let failure = error as? ReadFailure, failure.isSignedOut { command = failure.command }
            }
            guard schedules[folder, default: ToolSchedule()].end(now, now: .now, failed: answer == nil) else { return refresh() }
            for account in preferences.accounts where account.activeSource == source && account.folderURL == folder {
                if let answer {
                    setProblem(nil, account.id)
                    if signIn?.account == account.id, signIn?.isWaiting == false { signIn = nil }
                    setUsage(answer, account.id, report: answer)
                } else if schedules[folder]?.showsProblem(hasNumbers: usage[account.id] != nil) == true {
                    setProblem(problem, account.id, signIn: command)
                }
            }
            refresh()
        }
    }

    private func read(_ source: Provider.Source, _ account: Account, _ folder: URL) async throws -> UsageSnapshot {
        if let problem = account.problem(of: folder) { throw ReadFailure(errorDescription: problem) }
        switch source {
        case .claudeTool:
            let isDefault = folder == Account(provider: .claude).folderURL
            return try await ClaudeReader.read(places: signInSetup.places, configDirectory: isDefault ? nil : folder, workDirectory: dataDirectory.appending(path: "work"))
        case .codexTool:
            return try await CodexReader.read(places: signInSetup.places, home: folder)
        }
    }

    /// For the moment the user opens the panel, or the Mac wakes.
    func refreshNow() {
        refreshBridgeStatus()
        for account in preferences.accounts { askTool(account, now: Date(), soon: true) }
        refresh()
    }

    /// `report` has just arrived, and `new` is what the panel shows because of it.
    private func setUsage(_ new: UsageSnapshot, _ id: UUID, report: UsageSnapshot) {
        if let account = preferences.accounts.first(where: { $0.id == id }) {
            let reading = watch.read(report, shown: new, of: account, in: preferences, now: .now)
            change { $0.update(with: reading) }
            reached.removeAll { old in reading.reached.contains { $0.id == old.id } }
            reached += reading.reached
        }
        guard usage[id] != new else { return }
        usage[id] = new
        minute = Date()
        save(usage, key: "usageByAccount")
    }

    #if DEBUG
    func setSampleUsage(_ new: UsageSnapshot, _ id: UUID) { setUsage(new, id, report: new) }
    func setSampleProblem(_ problem: String, _ id: UUID, signIn command: String? = nil) { setProblem(problem, id, signIn: command) }
    #endif

    private func replan(now: Date) {
        let new = AlarmPlanner.plan(accounts: preferences.accounts, reset: { self.kinds($0).contains($1) ? self.state($0, $1, now: now).reset : nil },
                                    isManual: { self.state($0, $1, now: now).isManual },
                                    custom: preferences.customAlarms, now: now, calendar: .current)
        change { $0.replan(new) }
        notifications.sync(alarms.plan, soundName: preferences.soundName, now: now)
    }

    /// Most checks change nothing. Then the views and the saved data stay as they are.
    private func change(isAnswer: Bool = false, _ body: (inout ActiveAlarms) -> Void) {
        var new = alarms
        body(&new)
        guard new != alarms else { return }
        if isAnswer { pause.begin(uptime: ProcessInfo.processInfo.systemUptime) }
        alarms = new
    }

    private static func lists(_ alarms: ActiveAlarms) -> [String: [PlannedAlarm]] {
        ["ringingAlarms": alarms.ringing, "snoozedAlarms": alarms.snoozed, "missedAlarms": alarms.missed]
    }

    /// macOS cannot plan a usage alarm, so its notification goes out now. If the older alarm of the same limit still rings,
    /// it gets the new text where it is, and the window needs no notification next to it.
    private func ring(_ alarm: PlannedAlarm, now: Date) {
        let isRinging = ringing.contains { $0.baseID == alarm.baseID }
        if notifications.isAuthorized && !(isRinging && usesWindow) { notifications.deliver(alarm, soundName: preferences.soundName) }
        fire(alarm, now: now, isRinging: isRinging)
    }

    private func fire(_ alarm: PlannedAlarm, now: Date, isRinging: Bool = false) {
        let useWindow = unanswered.contains(alarm.id) || !notifications.isAuthorized
        // Otherwise the notification alone is enough.
        guard preferences.ringUntilStopped || useWindow || isRinging else { return }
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
        let hasMoved = alarmWindow.show(first, waiting: ringing.count - 1, snoozeMinutes: preferences.snoozeMinutes) { [weak self] in
            self?.answer(.ringing, first) { self?.stop(first) }
        } onSnooze: { [weak self] in
            self?.answer(.ringing, first) { self?.snooze(first) }
        }
        // A window that opens, or moves up from the lower edge of the screen, can come under the pointer during a click.
        if hasMoved { pause.begin(uptime: ProcessInfo.processInfo.systemUptime) }
    }

    /// For every button that answers an alarm, in the window and in the panel.
    func answer(_ kind: AlarmRow.Kind, _ alarm: PlannedAlarm, action: () -> Void) {
        let isRepeatedKey = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
        if pause.allowsAnswer(in: AlarmRow(kind, alarm), uptime: ProcessInfo.processInfo.systemUptime, isRepeatedKey: isRepeatedKey) { action() }
    }

    /// Stops only this alarm. The others keep ringing.
    func stop(_ alarm: PlannedAlarm) {
        change(isAnswer: true) { $0.stop(alarm, now: .now) }
        refresh()
    }

    /// Silences only this alarm now, and rings it again after the length from the settings.
    func snooze(_ alarm: PlannedAlarm) {
        let now = Date()
        change(isAnswer: true) { $0.snooze(alarm, until: now + Double(preferences.snoozeMinutes * 60), now: now) }
        refresh()
    }

    func cancelSnooze(_ alarm: PlannedAlarm) {
        change(isAnswer: true) { $0.cancelSnooze(alarm) }
        refresh()
    }

    func dismissMissed(_ alarm: PlannedAlarm) { change(isAnswer: true) { $0.dismissMissed(alarm) } }

    func previewSound() { ringer.playOnce(soundName: preferences.soundName) }

    // MARK: Claude Code connection

    func bridge(for account: Account) -> StatusLineBridge? { account.bridge(dataDirectory) }

    func refreshBridgeStatus() {
        for account in preferences.accounts { bridgeStatus[account.id] = bridge(for: account)?.status }
        let status = Dictionary(uniqueKeysWithValues: taskHooks.map { ($0, $0.status) })
        if status != taskStatus { taskStatus = status }
    }

    func setConnected(_ connect: Bool, _ account: Account) {
        guard let bridge = bridge(for: account) else { return }
        setProblem(connect ? account.folderURL.flatMap(account.problem) : nil, account.id)
        guard problems[account.id] == nil else { return }
        do {
            if connect { try bridge.connect() } else { try bridge.disconnect() }
        } catch {
            setProblem(error.localizedDescription, account.id)
        }
        refreshBridgeStatus()
    }

    // MARK: Tasks of Claude Code and Codex

    /// For the usual folder of each tool, and for the login folders of all accounts.
    var taskHooks: [TaskHooks] { preferences.taskHooks(dataDirectory) }

    var connectedTools: [TaskTool] { TaskTool.allCases.filter { tool in taskStatus.contains { $0.key.tool == tool && $0.value == .connected } } }

    func setTasksConnected(_ connect: Bool, _ hooks: TaskHooks) {
        let before = connectedTools
        do {
            taskProblem = nil
            if connect, hooks.tool == .codex, !before.contains(.codex) {
                // What an earlier connection has left says nothing about this one.
                try? FileManager.default.removeItem(at: hooks.eventsURL)
                hasSeenCodexTask = false
            }
            if connect { try hooks.connect() } else { try hooks.disconnect() }
        } catch {
            taskProblem = TaskProblem(hooks: hooks, text: error.localizedDescription)
        }
        refreshBridgeStatus()
        // What happened before does not count.
        if before.isEmpty { taskWatch = TaskWatch(now: .now) }
        refresh()
    }

    private func disconnectUnusedTasks() {
        for hooks in preferences.unusedTasks(taskStatus, dataDirectory) { try? hooks.disconnect() }
        refreshBridgeStatus()
    }

    /// Where the hooks of the connected tools leave their files.
    private var eventFolders: [URL] { connectedTools.map { TaskHooks(tool: $0, loginFolder: dataDirectory, dataDirectory: dataDirectory).eventsURL } }

    private func checkTasks(now: Date) {
        let tools = connectedTools
        guard !tools.isEmpty else {
            // The tool can be writing its settings right now.
            if taskStatus.values.contains(.unreadableSettings) { return }
            change { $0.updateTasks { _ in nil } }
            if !runningTasks.isEmpty { runningTasks = [:] }
            if !finishedTasks.isEmpty { finishedTasks = [] }
            sessions = []
            return
        }
        sessions = tools.flatMap { tool in
            let folder = TaskHooks(tool: tool, loginFolder: dataDirectory, dataDirectory: dataDirectory).eventsURL, sessions = TaskSession.load(from: folder, tool: tool)
            TaskSession.cleanUp(sessions, in: folder, now: now)
            return sessions
        }
        if !hasSeenCodexTask, sessions.contains(where: { $0.tool == .codex }) { hasSeenCodexTask = true }
        let report = taskWatch.update(sessions, minutes: preferences.taskMinutes, now: now)
        let running = Dictionary(grouping: report.working.values, by: \.self).mapValues(\.count)
        if runningTasks != running { runningTasks = running }
        change { taskWatch.goOn($0.update(with: report, now: now)) }
        let recent = report.finished.reversed() + finishedTasks.filter { old in !report.finished.contains { $0.id == old.id } }
        let last = Array(recent.filter { now.timeIntervalSince($0.date) < 86400 }.prefix(5))
        if finishedTasks != last { finishedTasks = last }

        for (how, alarm) in preferences.taskNotices(report, shown: shownTasks, now: now) {
            if how == .alarm {
                change { $0.makeWay(for: alarm) }
                reached.append(alarm)
                if alarm.id == PlannedAlarm.allTasksID { banner.drop(PlannedAlarm.eachTaskID) }
            } else {
                showBanner(alarm)
            }
        }
    }

    private func shownTasks(_ how: TaskNotice) -> [FinishedTask] {
        if how == .alarm { return (alarms.ringing + alarms.plan + alarms.missed).first { $0.baseID == PlannedAlarm.eachTaskID }?.tasks ?? [] }
        let isShown = notifications.isAuthorized ? bannerTasks.date.timeIntervalSinceNow > -BannerWindow.length : banner.contains(PlannedAlarm.eachTaskID)
        return isShown ? bannerTasks.tasks : []
    }

    /// Silent. As a notification of macOS if the user and macOS permit it, or else in a small window.
    private func showBanner(_ message: PlannedAlarm) {
        if message.id == PlannedAlarm.eachTaskID { bannerTasks = (message.tasks ?? [], .now) }
        Task {
            await notifications.updateStatus()
            guard notifications.isAuthorized else { return banner.show(message) }
            var message = message
            // An alarm with the same id must stay in the list of macOS.
            message.id = "banner.\(message.id)"
            notifications.deliver(message, soundName: nil)
        }
    }

    // MARK: Settings window

    var settingsState: SettingsState {
        let login = SMAppService.mainApp.status
        return SettingsState(preferences: preferences, selectedAccount: selectedAccount, page: settingsPage, withUsage: Set(usage.keys), problems: problems, signedOut: signedOut, signIn: signIn, bridgeStatus: bridgeStatus,
                             taskStatus: taskStatus, taskProblem: taskProblem, hasSeenCodexTask: hasSeenCodexTask, opensAtLogin: login == .enabled,
                             loginProblem: loginProblem, dataDirectory: dataDirectory)
    }

    /// What the user has done in the settings window.
    func take(_ change: SettingsChange) {
        let account = preferences.accounts.first { $0.id == change.account }
        switch change.kind {
        case .preferences:
            guard let new = change.preferences else { return }
            // The same as the button on the card. First, because the end of a sign-in can change the folder.
            if let account = preferences.accounts.first(where: { $0.id == signIn?.account }),
               new.accounts.contains(where: { $0.id == account.id && $0.limits == .noLimits }) { setNoLimits(account) }
            var changed = preferences
            changed.takeSettings(from: new)
            preferences = changed
        case .select: if selectedAccount != change.account { selectedAccount = change.account }
        case .page: settingsPage = change.page ?? 0
        case .add: change.provider.map(addAccount)
        case .remove: account.map(removeAccount)
        case .setFolder: if let account { setFolder(change.folder, for: account) }
        case .clearUsage:
            account.map(clearUsage)
            refresh()
        case .signIn: if let account { signIn(account, replaces: change.isOn) }
        case .cancelSignIn: cancelSignIn()
        case .copyLink: copySignInLink()
        case .connect: if let account { setConnected(change.isOn, account) }
        case .connectTasks: if let hooks = change.hooks { setTasksConnected(change.isOn, hooks) }
        case .openAtLogin: openAtLogin(change.isOn)
        case .requestPermission: notifications.requestPermission()
        case .previewSound: previewSound()
        case .refresh:
            loginProblem = nil
            refreshBridgeStatus()
        case .quit: NSApp.terminate(nil)
        }
    }

    private func openAtLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = error.localizedDescription
        }
        if on && SMAppService.mainApp.status == .requiresApproval {
            loginProblem = "Allow LimitBell in System Settings > General > Login Items."
        }
    }

    private func save(_ value: some Encodable, key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
