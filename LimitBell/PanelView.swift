import AppKit
import Observation

extension Provider {
    var color: NSColor {
        switch self {
        case .chatGPT: Ink.green
        case .codex: Ink.indigo
        case .claude: Ink.orange
        case .gemini: Ink.blue
        }
    }
}

/// What the panel shows, and what is open in it. It stays when the panel closes, so that the panel opens as the user has left it.
@Observable final class PanelView {
    @ObservationIgnored let store: AppStore
    /// The height of the screen without the menu bar. Only the pictures set it.
    @ObservationIgnored var screenHeight: CGFloat?
    @ObservationIgnored var showSettings: () -> Void = {}
    /// Moves on while the panel is open.
    private(set) var time = Date()

    private struct Place: Hashable {
        let account: UUID, kind: LimitKind
    }
    /// The card that is open, if there are several.
    private var expanded: UUID?
    private var confirmsRemoval = false
    /// The box of "Adjust", with the time left that the user can change in it.
    private var adjusting: [Place: Int] = [:]
    /// "Custom" is chosen, also if the time is one of the usual ones.
    private var isCustomAlarm: Set<Place> = []
    @ObservationIgnored private var levelEditors: [Place: UsageLevelsEditor] = [:]
    /// The own alarm whose form is open.
    var editing: UUID?

    init(_ store: AppStore, editing: UUID? = nil, screenHeight: CGFloat? = nil) {
        (self.store, self.editing, self.screenHeight) = (store, editing, screenHeight)
    }

    func open() {
        time = .now
        store.refreshNow()
        Task { await store.notifications.updateStatus(); store.refresh() }
    }

    func tick() { time = .now }

    /// The panel closes, or a card folds, while a number is being typed.
    func finish() { for editor in levelEditors.values { editor.finish() } }

    var content: Element {
        // An alarm or a report can arrive between two ticks.
        let now = max(time, store.minute)
        return column(0) {
            if !store.ringing.isEmpty { ringingBanners(store.ringing) }
            // The panel must fit on a small screen. The ringing alarms stay in view, and the part below them scrolls.
            scroll({ [screenHeight] above in max(min(620, (screenHeight ?? NSScreen.main?.visibleFrame.height ?? 800) - 60 - above), 120) }, column(12, Box(padding: 14, fills: true)) {
                if let copy = store.keptSettings { keptSettingsMessage(copy) }
                for alarm in store.missed {
                    waitingRow(.missed, alarm, icon: "bell.slash.fill", state: "Missed", detail: "Missed: \(Format.moment(alarm.fireDate, now: now))",
                               button: "OK", hint: "Hide the missed alarm") { [store] in store.dismissMissed(alarm) }
                }
                for alarm in store.snoozed {
                    waitingRow(.snoozed, alarm, icon: "zzz", state: "Snoozed", detail: "Rings again at \(Format.moment(alarm.fireDate, now: now)), in \(Format.countdown(to: alarm.fireDate, from: now))",
                               button: "Cancel", hint: "Cancel snooze") { [store] in store.cancelSnooze(alarm) }
                }
                for account in store.preferences.accounts { accountCard(account, now) }
                if store.preferences.accounts.isEmpty { text("Add an account to see its limits.", .body, Ink.secondary) }
                if !store.connectedTools.isEmpty { tasksSection(now) }
                customAlarmsSection(now)
                if store.notifications.isDenied { deniedHint }
            })
            line()
            footer
        }
    }

    private var footer: Element {
        row(8, Box(horizontal: 14, top: 8, bottom: 8)) {
            menu("Add account", symbol: "plus", Provider.allCases.map { provider in
                .item(provider.title) { [self] in
                    store.addAccount(provider)
                    showSettings()
                }
            })
            space()
            button(symbol: "gearshape", width: 22) { [self] in showSettings() }.says("Settings").help("Settings")
            button(symbol: "power", width: 22) { NSApp.terminate(nil) }.says("Quit LimitBell").help("Quit LimitBell")
        }
    }

    // MARK: Alarms that ring or wait

    /// Every alarm that rings has its own buttons.
    private func ringingBanners(_ alarms: [PlannedAlarm]) -> Element {
        column(6, Box(horizontal: 14, top: 14, fills: true)) {
            for alarm in alarms.prefix(ActiveAlarms.mostBanners) {
                row(8, Box(fill: Ink.alarm, radius: 8, padding: 10)) {
                    symbol("bell.and.waves.left.and.right.fill", .body.weight(.semibold), width: 25)
                    title(alarm, .body.weight(.semibold), lines: alarm.baseID.hasPrefix("tasks.") ? 3 : 2).help(alarm.title)
                    space()
                    button("Snooze \(Format.duration(minutes: store.preferences.snoozeMinutes))") { [store] in store.answer(.ringing, alarm) { store.snooze(alarm) } }
                    button("Stop", .prominent) { [store] in store.answer(.ringing, alarm) { store.stop(alarm) } }
                }.id(alarm.baseID)
            }
            if alarms.count > ActiveAlarms.mostBanners {
                row(0, Box(horizontal: 10)) { text(Format.waiting(alarms.count - ActiveAlarms.mostBanners), .caption, Ink.secondary) }
            }
        }
    }

    /// Return stops the first alarm that rings.
    func pressReturn() { if let first = store.ringing.first { store.answer(.ringing, first) { store.stop(first) } } }

    /// An alarm that does not ring now: a snoozed one, or one that came too late.
    private func waitingRow(_ kind: AlarmRow.Kind, _ alarm: PlannedAlarm, icon: String, state: String, detail: String, button name: String, hint: String, action: @escaping () -> Void) -> Element {
        row(8, Box(fill: Ink.card, radius: 8, padding: 10)) {
            symbol(icon, .callout, Ink.orange).says(state)
            column(1) {
                title(alarm, .callout, lines: 1).help(alarm.title)
                text(detail, .caption, Ink.secondary)
            }
            space()
            button(name, .link) { [store] in store.answer(kind, alarm, action: action) }.says(hint)
        }.id(alarm.id)
    }

    /// Stays until the user clicks OK, also after a restart. `copy`: the path of the copy; empty when it could not be written to a file.
    private func keptSettingsMessage(_ copy: String) -> Element {
        column(8, Box(fill: Ink.alarm, radius: 8, padding: 10, fills: true)) {
            row(8) {
                symbol("exclamationmark.triangle.fill", .body.weight(.semibold), width: 17)
                text("LimitBell could not read your settings", .body.weight(.semibold))
            }
            text(copy.isEmpty ? "It started with new settings. Your old accounts and alarms are kept inside the app's preferences."
                 : "It started with new settings. Your old accounts and alarms are kept in a copy.")
            row {
                if FileManager.default.fileExists(atPath: copy) {
                    button("Show the copy", small: true) { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: copy)]) }
                }
                button("OK", small: true) { [store] in store.dismissKeptSettings() }
            }
        }
    }

    private var deniedHint: Element {
        column(4, Box(horizontal: 4, fills: true)) {
            text("Notifications are off. Alarms open a LimitBell window instead, and only while LimitBell is running.", .callout, Ink.secondary)
            button("Notification settings", .link) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            }
        }
    }

    // MARK: Accounts

    /// One account: short lines when closed, everything adjustable when open.
    private func accountCard(_ account: Account, _ now: Date) -> Element {
        let isOnly = store.preferences.accounts.count == 1, isExpanded = isOnly || expanded == account.id
        return column(10, Box(fill: Ink.card, radius: 10, padding: 12, fills: true)) {
            if isOnly {
                header(account, now, isExpanded: nil)
            } else {
                tappable(header(account, now, isExpanded: isExpanded), says: headerText(account, now), help: isExpanded ? "Hides the details" : "Shows alarms and reset times") { [self] in
                    finish()
                    (confirmsRemoval, adjusting, isCustomAlarm) = (false, [:], [])
                    expanded = isExpanded ? nil : account.id
                }
            }
            sourceHint(account, now)
            for kind in store.kinds(account) {
                if isExpanded { limitSection(account, kind, now).id(kind) } else { compactRow(account, kind, now) }
            }
            if isExpanded { bottomRow(account, now) }
        }.id(account.id)
    }

    private func plan(_ account: Account) -> String? {
        guard account.activeSource != nil, store.preferences.accountSharingFolder(with: account) == nil else { return nil }
        return store.usage[account.id]?.plan?.capitalized
    }
    private func isOld(_ account: Account, _ now: Date) -> Bool { store.isStale(account, now: now) && !store.kinds(account).isEmpty }
    private func headerText(_ account: Account, _ now: Date) -> String {
        [account.title, plan(account), isOld(account, now) ? "Old data" : nil].compactMap(\.self).joined(separator: ", ")
    }

    private func header(_ account: Account, _ now: Date, isExpanded: Bool?) -> Element {
        row(7) {
            dot(account.provider.color)
            text(account.title, .headline, Ink.title, lines: 1)
            if let plan = plan(account) { text(plan, .caption, Ink.secondary, keeps: true) }
            space(8)
            if isOld(account, now) { symbol("exclamationmark.triangle.fill", .caption, Ink.orange).says("Old data").help("Old data") }
            if let isExpanded { symbol("chevron.right", .caption.weight(.semibold), Ink.secondary, turned: isExpanded) }
        }
    }

    private func compactRow(_ account: Account, _ kind: LimitKind, _ now: Date) -> Element {
        let state = store.state(account, kind, now: now)
        let time = state.reset.map { state.hasPassed ? "reset" : Format.countdown(to: $0, from: now) } ?? (state.usedPercentage == nil ? "not set" : "ready")
        let hasAlarm = account[alarm: kind].isEnabled || !account[levels: kind].percentages.isEmpty && store.showsUsageAlarms(account, kind)
        let words = [kind.shortTitle, state.usedPercentage.map(Format.percent), hasAlarm ? "Alarm on" : nil, time].compactMap(\.self)
        return tight(row(8, Box(fills: true)) {
            text(kind.shortTitle, .callout, Ink.secondary, lines: 1, width: 36)
            if let used = state.usedPercentage {
                bar(used)
                text(Format.percent(used), .callout, lines: 1, width: 40, trailing: true)
            } else {
                space()
            }
            if hasAlarm { symbol("bell.fill", .caption, Ink.secondary) }
            text(time, .callout, Ink.secondary, lines: 1, width: 60, trailing: true)
        }, says: words.joined(separator: ", "))
    }

    /// VoiceOver reads it as one line.
    private func tight(_ row: Element, says words: String) -> Element {
        Element(Line.self) {
            $0.content.set([row])
            $0.words = words
        }
    }

    /// Asks inside the card, because a dialog would close the panel.
    private func bottomRow(_ account: Account, _ now: Date) -> Element {
        row {
            if confirmsRemoval {
                text("Remove this account and its alarms?")
                space()
                button("Cancel", small: true) { [self] in confirmsRemoval = false }
                button("Remove", small: true) { [self] in
                    confirmsRemoval = false
                    store.removeAccount(account)
                }
            } else {
                if account.activeSource != nil, !store.kinds(account).isEmpty, let usage = store.usage[account.id] {
                    let isOld = store.isStale(account, now: now), age = Format.countdown(to: now, from: usage.capturedAt)
                    text(isOld ? "Old data, updated \(age) ago" : "Updated \(age) ago", .caption, isOld ? Ink.orange : Ink.secondary)
                }
                space()
                button(symbol: "trash", title: "Remove account", face: .caption) { [self] in confirmsRemoval = true }
            }
        }
    }

    /// Tells what is missing while an account has no numbers yet, or why its source failed.
    @Elements private func sourceHint(_ account: Account, _ now: Date) -> [Element] {
        let signIn = store.signIn.flatMap { $0.account == account.id ? $0 : nil }
        if account.limits == .noLimits {
            text("No limits on this plan.", .callout, Ink.secondary)
        } else if let signIn, signIn.isWaiting {
            column(8, Box(fills: true)) {
                text("Finish the sign-in in your browser.", .callout)
                if let note = account.provider.signInNote { text(note, .callout, Ink.secondary) }
                if signIn.hasLink { text("Does the browser have the wrong account? Copy the link and open it in a private window.", .callout, Ink.secondary) }
                row {
                    button(signIn.isCopied ? "Link copied" : "Copy link", small: true, enabled: signIn.hasLink) { [store] in store.copySignInLink() }
                    button("Cancel", small: true) { [store] in store.cancelSignIn() }
                    if account.provider == .claude { noLimitsButton(account) }
                }
            }
        } else if let owner = store.preferences.accountSharingFolder(with: account) {
            column(8, Box(fills: true)) {
                text("This account has no login of its own yet. It would only repeat the numbers of “\(owner.title)”.", .callout, Ink.secondary)
                if let folder = store.preferences.newFolder(for: account) {
                    text("Sign in with the other account. LimitBell makes the new folder \(folder) for it.", .callout, Ink.secondary)
                }
                if let note = account.provider.signInNote { text(note, .callout, Ink.secondary) }
                // The command for Terminal needs a second step there: to choose the new folder.
                if let problem = signIn?.problem { text(problem + " You can also do it in Terminal. Settings > Accounts shows how.", .callout, Ink.orange) }
                row {
                    signInButton(account)
                    noLimitsButton(account)
                }
            }
        } else if account.activeSource != nil, let problem = store.problems[account.id] {
            if store.signedOut[account.id] != nil {
                // Why the sign-in failed tells more than that it is missing.
                if let signIn { signInProblem(signIn) } else { text(problem, .callout, Ink.orange) }
                if let note = account.provider.signInNote { text(note, .callout, Ink.secondary) }
                row {
                    signInButton(account)
                    if account.provider == .claude { noLimitsButton(account) }
                }
            } else {
                text(problem, .callout, Ink.orange)
            }
            // A limit that had numbers before has no "Adjust".
            if store.usage[account.id]?.isOlderThanADay(now) == true {
                text("If this stays, you can set the times yourself. First turn off “Read usage automatically” in Settings > Accounts.", .callout, Ink.secondary)
            }
        } else if store.usage[account.id] == nil {
            if let source = account.activeSource { text(source == .claudeTool ? "Asking Claude Code…" : "Asking Codex…", .callout, Ink.secondary) }
        } else if store.kinds(account).isEmpty {
            text("This plan reports no limits.", .callout, Ink.secondary)
        }
    }

    private func signInButton(_ account: Account) -> Element {
        button("Sign in…", small: true, enabled: store.signIn?.isWaiting != true) { [store] in store.signIn(account) }
    }

    private func noLimitsButton(_ account: Account) -> Element {
        button("Plan has no limits", small: true) { [store] in store.setNoLimits(account) }
    }

    private func signInProblem(_ signIn: SignInState) -> Element {
        text((signIn.problem ?? "") + (signIn.command.map { " You can also open Terminal, type this command and sign in: \($0)" } ?? ""), .callout, Ink.orange)
    }

    // MARK: One limit

    private static let presets = [0, 5, 10, 15, 30, 60]

    private func limitSection(_ account: Account, _ kind: LimitKind, _ now: Date) -> Element {
        let state = store.state(account, kind, now: now), canAdjust = store.canAdjust(account, kind), place = Place(account: account.id, kind: kind)
        let alarm = account[alarm: kind], isAdjusting = canAdjust && adjusting[place] != nil
        let isCustom = isCustomAlarm.contains(place) || !Self.presets.contains(alarm.minutesBefore)
        let choices = [("At the reset", 0)] + Self.presets.dropFirst().map { ("\($0) min before", $0) } + [("Custom", -1)]
        return column(8, Box(bottom: 6, fills: true)) {
            row {
                text(kind.title, .body.weight(.medium))
                space()
                if let used = state.usedPercentage { text(Format.percent(used), .body.weight(.semibold)).says("\(Format.percent(used)) used") }
            }
            if let used = state.usedPercentage { bar(used) }
            row {
                text(resetText(state, now), .callout, Ink.secondary)
                space()
                if canAdjust {
                    button(isAdjusting ? "Done" : "Adjust", .link) { [self] in
                        adjusting[place] = isAdjusting ? nil : minutesLeft(account, kind)
                    }.says("Adjust \(kind.title) reset time")
                }
            }
            if isAdjusting { manualEditor(account, kind, adjusting[place] ?? 0) { [self] in adjusting[place] = $0 } }
            row {
                toggle("Reset alarm", alarm.isEnabled) { [store] on in
                    store.change(account) { $0[alarm: kind].isEnabled = on }
                    if on { store.notifications.requestPermission() }
                }
                space()
                // -1 stands for "Custom".
                popup("When", choices.map { (title: $0.0, value: $0.1) }, isCustom ? -1 : alarm.minutesBefore, lineBefore: -1, small: true, enabled: alarm.isEnabled) { [self] new in
                    if new == -1 { isCustomAlarm.insert(place) } else {
                        isCustomAlarm.remove(place)
                        store.change(account) { $0[alarm: kind].minutesBefore = new }
                    }
                }
            }
            if alarm.isEnabled && isCustom {
                row {
                    space()
                    durationField(kind, alarm.minutesBefore, small: true) { [store] new in store.change(account) { $0[alarm: kind].minutesBefore = new } }
                    text("before", .callout, Ink.secondary, keeps: true)
                }
            }
            if alarm.isEnabled && state.reset == nil {
                text(state.usedPercentage == nil
                     ? "This alarm cannot ring yet, because the reset time is not known." + (canAdjust ? " Click Adjust to set it." : "")
                     : "The alarm is ready. It gets its time when the next window starts.", .caption, Ink.orange)
            }
            if alarm.isEnabled, alarm.minutesBefore > 0, let reset = state.reset, reset > now, reset.addingTimeInterval(Double(-alarm.minutesBefore * 60)) <= now {
                text("That time has passed for this reset. The alarm waits for the next one.", .caption, Ink.orange)
            }
            if store.showsUsageAlarms(account, kind) {
                levelsEditor(place, account).content(account[levels: kind], used: state.usedPercentage.map { Int($0.rounded()) } ?? 0,
                                                     reached: store.reached(account, kind, now: now), spent: store.spentLevels(account, kind, now: now))
            }
        }
    }

    private func resetText(_ state: LimitState, _ now: Date) -> String {
        guard let reset = state.reset else { return state.usedPercentage == nil ? "Reset time not set" : "Starts with your next message" }
        let moment = Format.moment(reset, now: now)
        if state.hasPassed { return "Reset \(moment)" }
        return "Resets \(moment), in \(Format.countdown(to: reset, from: now))" + (state.isManual ? " (set by you)" : "")
    }

    private func levelsEditor(_ place: Place, _ account: Account) -> UsageLevelsEditor {
        if let editor = levelEditors[place] { return editor }
        let editor = UsageLevelsEditor(kind: place.kind) { [store] in
            store.preferences.accounts.first { $0.id == place.account }?[levels: place.kind] ?? UsageLevels([])
        } save: { [store] new in
            store.change(account) { $0[levels: place.kind] = new }
        } onAdd: { [store] in store.notifications.requestPermission() }
        levelEditors[place] = editor
        return editor
    }

    // MARK: Times set by hand

    /// The box starts with the time that is left now.
    private func minutesLeft(_ account: Account, _ kind: LimitKind) -> Int {
        let now = Date(), reset = account.manual.reset(kind, now: now, calendar: .current) ?? store.usage[account.id]?[kind]?.resetsAt
        let left = reset.map { Int($0.timeIntervalSince(now) / 60) } ?? 0
        return left > 0 ? left : kind == .fiveHour ? 300 : 7 * 1440
    }

    func manualEditor(_ account: Account, _ kind: LimitKind, _ minutesLeft: Int, setLeft: @escaping (Int) -> Void) -> Element {
        let manual = account.manual, calendar = Calendar.current
        return column(8, Box(fill: Ink.form, radius: 8, padding: 10, fills: true)) {
            toggle("Set the reset time myself", box: true, manual.isEnabled(kind)) { [self] in setManual($0, account, kind) }
            if manual.isEnabled(kind) {
                row {
                    if kind == .weekly {
                        popup("Day", (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }.map { (title: calendar.weekdaySymbols[$0 - 1], value: $0) }, manual.weekday) { [store] day in
                            store.change(account) { $0.manual.weekday = day }
                        }
                    }
                    dateField("Time", kind == .fiveHour ? manual.fiveHourReset : calendar.date(bySettingHour: manual.hour, minute: manual.minute, second: 0, of: .now) ?? .now, showsDay: false) { [store] new in
                        store.change(account) {
                            if kind == .fiveHour { return $0.manual.fiveHourReset = ManualTimes.nextOccurrence(ofTimeIn: new, after: .now, calendar: calendar) }
                            let parts = calendar.dateComponents([.hour, .minute], from: new)
                            ($0.manual.hour, $0.manual.minute) = (parts.hour!, parts.minute!)
                        }
                    }
                }
                text("Or enter the time left:", .callout, Ink.secondary)
                row {
                    durationField(kind, minutesLeft, setLeft)
                    button("Set", enabled: minutesLeft > 0) { [store] in
                        store.change(account) { $0.manual.setReset(kind, minutesFromNow: minutesLeft, now: .now, calendar: .current) }
                    }
                }
            }
        }
    }

    /// Starts from the reported reset time, so that the user only corrects it.
    private func setManual(_ on: Bool, _ account: Account, _ kind: LimitKind) {
        let now = Date(), reported = store.usage[account.id]?[kind]?.resetsAt
        store.change(account) { account in
            if kind == .fiveHour {
                account.manual.fiveHourEnabled = on
                if on && account.manual.fiveHourReset <= now {
                    account.manual.fiveHourReset = reported.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(5 * 3600)
                }
            } else {
                account.manual.weeklyEnabled = on
                if on, let reported {
                    let parts = Calendar.current.dateComponents([.weekday, .hour, .minute], from: reported)
                    (account.manual.weekday, account.manual.hour, account.manual.minute) = (parts.weekday!, parts.hour!, parts.minute!)
                }
            }
        }
    }

    // MARK: Tasks

    /// How many tasks of Claude Code and Codex run, and the last ones that are done.
    private func tasksSection(_ now: Date) -> Element {
        column(4, Box(horizontal: 4, fills: true)) {
            row(8) {
                symbol("checklist", .callout, Ink.secondary, width: 16)
                text(TaskWatch.text(running: store.runningTasks, connected: store.connectedTools), .callout, Ink.secondary)
            }
            for task in store.finishedTasks {
                let name = task.name.isEmpty ? "Unknown project" : task.name, time = Format.moment(task.date, now: now)
                tight(row(6, Box(fills: true)) {
                    symbol(task.hasFailed ? "exclamationmark.triangle.fill" : "checkmark", .caption, task.hasFailed ? Ink.orange : Ink.secondary, width: 18)
                    text(name, .caption, Ink.secondary, lines: 1, middle: true).help(task.name)
                    if store.connectedTools.count > 1 { text(task.tool.name, .caption, Ink.tertiary, keeps: true) }
                    space()
                    text(time, .caption, Ink.secondary, keeps: true)
                }, says: "\(task.hasFailed ? "Stopped with an error" : "Finished"), \(name), \(task.tool.name), \(time)").id(task.id)
            }
        }
    }

    // MARK: Own alarms

    private func customAlarmsSection(_ now: Date) -> Element {
        column(8, Box(horizontal: 4, fills: true)) {
            row {
                text("My alarms", .headline, Ink.title)
                space()
                button(symbol: "plus") { [self] in addAlarm() }.says("Add alarm").help("Add alarm")
            }
            for alarm in store.preferences.customAlarms {
                alarmRow(alarm, now).id(alarm.id)
                if editing == alarm.id { alarmForm(alarm).id("form \(alarm.id)") }
            }
        }
    }

    private func alarmRow(_ alarm: CustomAlarm, _ now: Date) -> Element {
        let next = alarm.nextFire(after: now, calendar: .current)
        return row {
            toggle("Enabled", showsName: false, alarm.isEnabled) { [store] on in
                store.change(alarm) {
                    // A one-time alarm in the past would switch itself off again: move it to the next such time.
                    if on && $0.repeats == .never && $0.date <= .now { $0.date = ManualTimes.nextOccurrence(ofTimeIn: $0.date, after: .now, calendar: .current) }
                    $0.isEnabled = on
                }
            }
            column(1) {
                text(alarm.label.isEmpty ? "Alarm" : alarm.label, lines: 1)
                text((next.map { "\(Format.moment($0, now: now)), in \(Format.countdown(to: $0, from: now))" } ?? "Off")
                     + (alarm.repeats == .never ? "" : " · \(alarm.repeats.title)"), .caption, Ink.secondary)
                // Not while the form is open: the row would grow with the first letter, and the form would jump.
                if editing != alarm.id, let note = alarm.noteText {
                    text(note, .caption, Ink.secondary, lines: 1).help(note)
                }
            }
            space()
            button(editing == alarm.id ? "Done" : "Edit", .link) { [self] in editing = editing == alarm.id ? nil : alarm.id }
        }
    }

    private func alarmForm(_ alarm: CustomAlarm) -> Element {
        column(8, Box(fill: Ink.form, radius: 8, padding: 10, fills: true)) {
            textField("Name", alarm.label) { [store] new in store.change(alarm) { $0.label = new } }.id("name")
            textField("Description (optional)", alarm.note ?? "", lines: 4) { [store] new in store.change(alarm) { $0.note = new.isEmpty ? nil : new } }.id("description")
            dateField("Time", alarm.date, showsDay: true) { [store] new in
                store.change(alarm) {
                    $0.date = new
                    if new > .now { $0.isEnabled = true }
                }
            }
            row {
                text("Repeat", keeps: true)
                popup("Repeat", CustomAlarm.Repeat.allCases.map { (title: $0.title, value: $0) }, alarm.repeats) { [store] new in store.change(alarm) { $0.repeats = new } }
                space()
                button("Delete") { [self] in
                    editing = nil
                    store.preferences.customAlarms.removeAll { $0.id == alarm.id }
                }
            }
        }
    }

    private func addAlarm() {
        let nextHour = Calendar.current.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
        let alarm = CustomAlarm(date: nextHour ?? .now.addingTimeInterval(3600))
        store.preferences.customAlarms.append(alarm)
        editing = alarm.id
        store.notifications.requestPermission()
    }
}

/// A row that VoiceOver reads as one sentence.
final class Line: Part {
    let content = Stack(frame: .zero)
    var words = ""
    override var fills: Bool { true }
    override func size(in width: CGFloat) -> NSSize { content.size(in: width) }
    override func arrange() {
        super.arrange()
        if content.superview == nil { addSubview(content) }
        content.frame = bounds
        content.arrange()
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { words }
    override func accessibilityChildren() -> [Any]? { [] }
}
