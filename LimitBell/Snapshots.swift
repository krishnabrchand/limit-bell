#if DEBUG
import AppKit

/// Draws the views with sample data into PNG files: `LimitBell -snapshots <folder>`.
/// Uses its own preferences and folders, never the real ones.
enum Snapshots {
    /// New for each run, also for the preferences, so that two runs at the same time do not disturb each other.
    static let root = FileManager.default.temporaryDirectory.appending(path: "limitbell-snapshots-\(UUID().uuidString)")
    private static let defaults = UserDefaults(suiteName: root.appending(path: "preferences").path)!

    /// For the app itself while it draws, so that it does not load or save the real preferences either.
    static func emptyStore() -> AppStore {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return AppStore(defaults: defaults, dataDirectory: root.appending(path: "app"))
    }

    static func write(to folder: URL) {
        let claude = root.appending(path: "claude")
        try? FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        var first = Preferences()
        first.accounts[0].folder = claude.path
        defaults.set(try? JSONEncoder().encode(first), forKey: "preferences")
        let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "data"))
        store.notifications.isSchedulingEnabled = false
        store.areToolsEnabled = false
        store.refreshBridgeStatus()
        capture(PanelView(store), folder.appending(path: "panel-empty.png"))

        let short = "Send it to the team before lunch."
        let long = "Check the numbers for this week first. Then write a short summary, add the two charts, and send everything to the team before lunch. Ask for comments until Monday, and put the final version in the shared folder. The template is in the same folder as last time, and the old reports are one level above it. Do not forget the list of open questions."
        let now = Date().timeIntervalSince1970
        func json(_ age: Int, _ five: Double, _ week: Double) -> Data {
            Data(#"{"captured_at":\#(Int(now) - age),"rate_limits":{"five_hour":{"used_percentage":\#(five),"resets_at":\#(Int(now) + 8100)},"seven_day":{"used_percentage":\#(week),"resets_at":\#(Int(now) + 280000)}}}"#.utf8)
        }
        store.setConnected(true, store.preferences.accounts[0])
        try? json(180, 76.4, 41).write(to: store.bridge(for: store.preferences.accounts[0])!.usageURL)
        store.refresh()
        store.preferences.accounts[0].fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 10)
        store.preferences.customAlarms = [
            CustomAlarm(label: "Weekly report", date: Date(timeIntervalSinceNow: 5000), note: short),
            CustomAlarm(label: "", date: Date(timeIntervalSinceNow: 90000), repeats: .weekly),
        ]
        store.preferences.accounts[0].weeklyAlarm = ResetAlarm(isEnabled: true, minutesBefore: 1440 + 150)
        capture(PanelView(store), folder.appending(path: "panel-one.png"))
        var sample = store.preferences.accounts[0]
        (sample.manual.weeklyEnabled, sample.manual.fiveHourEnabled) = (true, true)
        sample.manual.fiveHourReset = Date(timeIntervalSinceNow: 8100)
        let editors = PanelView(store)
        capture(322, folder.appending(path: "editors.png")) {
            column(8, Box(padding: 16, fills: true)) { for kind in LimitKind.allCases { editors.manualEditor(sample, kind, kind == .fiveHour ? 134 : 7 * 1440) { _ in } } }
        }

        // The form of an own alarm, and the window that opens when it rings.
        let alarm = store.preferences.customAlarms[0]
        func window(_ alarm: PlannedAlarm) -> Element { AlarmWindow.content(alarm, waiting: 0, snoozeMinutes: 10) {} onSnooze: {} }
        let lines = "Buy milk\nBuy bread\nCall the office\nBook the room\nSend the report"
        for (name, note) in [("empty", nil), ("short", short), ("lines", lines), ("long", long)] as [(String, String?)] {
            store.preferences.customAlarms[0].note = note
            capture(PanelView(store, editing: alarm.id), folder.appending(path: "alarm-form-\(name).png"))
            let ringing = AlarmPlanner.plan(accounts: [], reset: { _, _ in nil }, custom: [store.preferences.customAlarms[0]], now: .now, calendar: .current)[0]
            capture(380, folder.appending(path: "alarm-window-\(name).png"), radius: 14) { window(ringing) }
        }
        capture(PanelView(store), folder.appending(path: "alarm-list-long.png"))
        store.preferences.customAlarms[0].note = lines
        capture(PanelView(store), folder.appending(path: "alarm-list-lines.png"))
        store.preferences.customAlarms[0].note = long
        let ringing = AlarmPlanner.plan(accounts: [], reset: { _, _ in nil }, custom: [store.preferences.customAlarms[0]], now: .now, calendar: .current)[0]
        let longText = InputCheck.measureLongText { window(ringing) }
        // Without accounts, the panel is far below its greatest height, so a jump would show.
        let accounts = store.preferences.accounts
        store.preferences.accounts = []
        store.preferences.customAlarms[0].note = nil
        let typingDescription = InputCheck.typeDescription(in: PanelView(store, editing: alarm.id)) { store.preferences.customAlarms[0].note }
        store.preferences.customAlarms[0].note = nil
        let undo = InputCheck.undo(in: PanelView(store, editing: alarm.id)) { store.preferences.customAlarms[0] }
        store.preferences.customAlarms[0].note = nil
        let returnKey = InputCheck.pressReturn(in: PanelView(store, editing: alarm.id)) { store.preferences.customAlarms[0].note }
        store.preferences.customAlarms[0] = alarm
        store.preferences.accounts = accounts
        store.preferences.customAlarms[0].note = nil
        let lowerEdge = InputCheck.typeAtLowerEdge(in: PanelView(store, editing: alarm.id, screenHeight: 420))
        store.preferences.customAlarms[0] = alarm

        store.preferences.accounts[0].name = "Work"
        var codex = Account(provider: .codex, name: "Work", folder: "~/.codex-work", showsInMenuBar: true)
        // Its small bell stands for a usage alarm only.
        codex[levels: .fiveHour] = UsageLevels([50, 100])
        let chatGPT = Account(provider: .chatGPT, folder: "~/.codex-sample-2")
        var gemini = Account(provider: .gemini, isAutomatic: false)
        gemini.manual.fiveHourEnabled = true
        gemini.manual.fiveHourReset = Date(timeIntervalSinceNow: 4000)
        store.preferences.accounts += [codex, chatGPT, gemini]
        var report = UsageSnapshot.parse(json(3000, 92, 10))!
        report.plan = "team"
        store.setSampleUsage(report, codex.id)
        (report.plan, report.fiveHour, report.capturedAt) = ("pro", nil, Date())
        store.setSampleUsage(report, chatGPT.id)
        // Short enough to show without scrolling.
        let secondAlarm = store.preferences.customAlarms.removeLast()
        capture(PanelView(store), folder.appending(path: "panel-several.png"))
        store.preferences.customAlarms.append(secondAlarm)
        store.preferences.accounts += [Account(provider: .claude, name: "Account 2", folder: claude.path),
                                       Account(provider: .claude, name: "Free", limits: .noLimits)]
        store.refreshBridgeStatus()
        capture(PanelView(store), folder.appending(path: "panel.png"))
        for (i, name) in [(4, "claude"), (1, "codex"), (3, "gemini")] {
            store.selectedAccount = store.preferences.accounts[i].id
            settings(store, "accounts", folder.appending(path: "settings-\(name).png"))
        }
        settings(store, "general", folder.appending(path: "settings-general.png"))

        let typing = InputCheck.run()
        let file = root.appending(path: "typing.txt")
        settings(store, "typing", file)
        let snoozeLength = ((try? String(contentsOf: file, encoding: .utf8)) ?? "snooze length: WRONG, no answer") + ", LimitBell has saved it \(store.preferences.snoozeMinutes == 2 ? "ok" : "WRONG")"
        store.preferences.snoozeMinutes = 10

        // Removing an account disconnects it and forgets its numbers.
        let removed = store.preferences.accounts[0]
        store.preferences.accounts.removeLast(2)
        store.refreshBridgeStatus()
        let wasConnected = store.bridgeStatus[removed.id] == .connected
        store.removeAccount(removed)
        let settings = (try? String(contentsOf: claude.appending(path: "settings.json"), encoding: .utf8)) ?? ""
        let removalWorks = wasConnected && !store.preferences.accounts.contains { $0.id == removed.id }
            && store.usage[removed.id] == nil && !settings.contains("statusLine")

        // A due alarm rings until stopped, and a one-time alarm then switches off.
        store.preferences.ringUntilStopped = true
        store.preferences.customAlarms = [CustomAlarm(label: "Test alarm", date: Date(timeIntervalSinceNow: 1))]
        RunLoop.main.run(until: .now + 1.2)
        store.refresh()
        let rang = store.ringing.map(\.title) == ["Test alarm"]
        capture(PanelView(store), folder.appending(path: "panel-ringing.png"))
        let window = store.alarmWindow.contentView
        if let window { CheckTools.save(window, folder.appending(path: "alarm-window.png")) }
        store.ringing.forEach(store.stop)
        let stopWorks = store.ringing.isEmpty && store.alarmWindow.contentView == nil
        let switchedOff = !store.preferences.customAlarms[0].isEnabled

        // Deleting the alarm, or the account with the alarm, stops the ringing too. Deleting another alarm does not.
        var owner = Account(provider: .gemini, isAutomatic: false)
        (owner.manual.fiveHourEnabled, owner.manual.fiveHourReset) = (true, Date(timeIntervalSinceNow: 1))
        owner.fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 0)
        let deleted = CustomAlarm(label: "Deleted alarm", date: Date(timeIntervalSinceNow: 3))
        store.preferences.accounts.append(owner)
        store.preferences.customAlarms.append(deleted)
        func isRinging(_ id: UUID) -> Bool { store.ringing.contains { $0.id.contains(id.uuidString) } && store.alarmWindow.contentView != nil }
        func isQuiet() -> Bool { store.ringing.isEmpty && store.alarmWindow.contentView == nil }
        RunLoop.main.run(until: owner.manual.fiveHourReset + 0.2)
        store.refresh()
        let accountRang = isRinging(owner.id)
        store.preferences.accounts.removeAll { $0.id == owner.id }
        let accountStops = accountRang && isQuiet()
        RunLoop.main.run(until: deleted.date + 0.2)
        store.refresh()
        let alarmRang = isRinging(deleted.id)
        store.preferences.customAlarms.removeFirst()
        let otherKeepsRinging = isRinging(deleted.id)
        store.preferences.customAlarms.removeAll()
        let alarmStops = alarmRang && isQuiet()

        // Alarms that ring together wait for each other, and every answer is for one alarm only.
        let together = ["First alarm", "Second alarm", "Third alarm", "Fourth alarm"].map { CustomAlarm(label: $0, date: Date(timeIntervalSinceNow: 1)) }
        store.preferences.customAlarms = together
        RunLoop.main.run(until: .now + 1.2)
        store.refresh()
        func waitingTitles() -> [String] { store.ringing.map(\.title) }
        let allRing = waitingTitles() == together.map(\.label)
        // LimitBell closes while they ring. The one-time alarms are already off, and still ring again.
        func restart() -> AppStore {
            let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "data"))
            store.notifications.isSchedulingEnabled = false
            store.areToolsEnabled = false
            store.refresh()
            return store
        }
        let second = restart()
        let ringAfterRestart = second.ringing == store.ringing && second.alarmWindow.contentView != nil && second.missed.isEmpty
            && second.preferences.customAlarms.allSatisfy { !$0.isEnabled }
        second.ringing.first.map(second.stop)
        let third = restart()
        let answeredStaysAnswered = third.ringing.map(\.title) == ["Second alarm", "Third alarm", "Fourth alarm"]
        for other in [second, third] { other.ringing.forEach(other.stop) }
        capture(PanelView(store), folder.appending(path: "panel-ringing-several.png"))
        if let window = store.alarmWindow.contentView { CheckTools.save(window, folder.appending(path: "alarm-window-several.png")) }
        // A double-click on Stop: the second click comes when the next alarm is already in the window.
        func click(snooze: Bool) { if let content = store.alarmWindow.contentView { InputCheck.clickRight(in: content, lower: snooze) } }
        click(snooze: false)
        click(snooze: false)
        let doubleClick = waitingTitles() == ["Second alarm", "Third alarm", "Fourth alarm"]
        RunLoop.main.run(until: .now + 0.6)
        // The window and the snooze use the new length at once.
        store.preferences.snoozeMinutes = 25
        click(snooze: true)
        let snoozesOne = waitingTitles() == ["Third alarm", "Fourth alarm"] && store.snoozed.map(\.title) == ["Second alarm"]
            && abs(store.snoozed[0].fireDate.timeIntervalSinceNow - 1500) < 5
        store.preferences.customAlarms.removeAll { $0.label == "Third alarm" }
        let deletesOne = waitingTitles() == ["Fourth alarm"] && store.snoozed.count == 1 && store.alarmWindow.contentView != nil
        // An answer on an old notification of another alarm leaves this one alone.
        store.stop(PlannedAlarm(id: "custom.\(together[0].id.uuidString)", title: "First alarm", body: "", fireDate: .now))
        let oldNotification = waitingTitles() == ["Fourth alarm"]
        store.ringing.forEach(store.stop)
        let allAnswered = isQuiet() && store.snoozed.count == 1
        store.snoozed.forEach(store.cancelSnooze)
        store.preferences.snoozeMinutes = 10
        // A long name, in the panel and in the window.
        store.preferences.customAlarms = [CustomAlarm(label: String(repeating: "A very long name for an alarm ", count: 9), date: Date(timeIntervalSinceNow: 1))]
        RunLoop.main.run(until: .now + 1.2)
        store.refresh()
        capture(PanelView(store), folder.appending(path: "panel-ringing-long.png"))
        store.ringing.forEach(store.stop)

        // In the panel, a double-click or a held key must answer one alarm only.
        store.preferences.customAlarms = (1...6).map { CustomAlarm(label: "Alarm \($0)", date: Date(timeIntervalSinceNow: 1)) }
        RunLoop.main.run(until: .now + 1.2)
        store.refresh()
        let answers = InputCheck.answerInPanel(PanelView(store)) { (store.ringing.map(\.title), store.snoozed.map(\.title)) }
        store.ringing.forEach(store.stop)
        store.snoozed.forEach(store.cancelSnooze)

        // An alarm that starts to ring behind the first one must not block a click on the first one.
        func ring(_ label: String, note: String? = nil) {
            store.preferences.customAlarms = store.preferences.customAlarms.filter { !$0.isEnabled } + [CustomAlarm(label: label, date: Date(timeIntervalSinceNow: 0.3), note: note)]
            RunLoop.main.run(until: .now + 0.35)
            store.refresh()
        }
        /// Clicks in the window at the moment when a second alarm starts to ring. The distance is measured in the window with only the first one.
        func clickWhileAnotherRings(_ button: Int, note: String?, _ distance: (NSRect) -> CGFloat) {
            store.ringing.forEach(store.stop)
            store.snoozed.forEach(store.cancelSnooze)
            store.preferences.customAlarms = []
            ring("First", note: note)
            RunLoop.main.run(until: .now + 0.6)
            guard let content = store.alarmWindow.contentView, InputCheck.buttons(in: content).count == 2 else { return }
            let place = CGSize(width: 50, height: content.bounds.maxY - distance(InputCheck.buttons(in: content)[button]))
            ring("Second")
            InputCheck.click(fromTopRight: place, in: content)
        }
        clickWhileAnotherRings(0, note: nil) { $0.midY }
        let countsAtOnce = waitingTitles() == ["Second"] && store.snoozed.isEmpty
        click(snooze: false)
        let secondClickWaits = waitingTitles().last == "Second"
        // The upper edge of Snooze, close to Stop, next to a long text. The buttons must not move when the line about the second alarm appears.
        clickWhileAnotherRings(1, note: "Check the numbers first, then write a summary and send it to the whole team before lunch.") { $0.maxY - 2 }
        let buttonsStay = waitingTitles() == ["Second"] && store.snoozed.map(\.title) == ["First"]
        store.ringing.forEach(store.stop)
        store.snoozed.forEach(store.cancelSnooze)
        store.preferences.customAlarms = []
        ring("Snoozed")
        store.ringing.forEach(store.snooze)
        ring("First")
        var next = ["Second", "Third", "Fourth"]
        let behind = InputCheck.answerWhileAnotherRings(PanelView(store)) { ring(next.removeFirst()) } alarms: { (store.ringing.map(\.title), store.snoozed.map(\.title)) }
        store.ringing.forEach(store.stop)
        store.snoozed.forEach(store.cancelSnooze)

        // Many long alarms and accounts on a small screen.
        let usual = store.preferences
        store.preferences.accounts += (1...3).map { _ in Account(provider: .gemini, isAutomatic: false) }
        store.preferences.customAlarms = (1...5).map { CustomAlarm(label: "\($0). " + String(repeating: "A very long name for an alarm ", count: 9), date: Date(timeIntervalSinceNow: 1)) }
        RunLoop.main.run(until: .now + 1.2)
        store.refresh()
        let small = capture(PanelView(store, screenHeight: 640), folder.appending(path: "panel-small-screen.png"))
        let large = capture(PanelView(store, screenHeight: 1400), folder.appending(path: "panel-ringing-many.png"))
        store.ringing.forEach(store.stop)
        // The ringing alarms take no space from the rest if the screen is large enough.
        let quiet = capture(PanelView(store, screenHeight: 1400), folder.appending(path: "panel-large-screen.png"))
        let heights = "panel height: \(Int(small.height)) on a screen of 640 \(small.height <= 640 && small.scroll >= 120 ? "ok" : "WRONG"), "
            + "\(Int(large.height)) on a large screen, of which \(Int(large.scroll)) scroll \(large.scroll == 620 && quiet.scroll == 620 && large.height <= 1400 ? "ok" : "WRONG"), "
            + "the ringing alarms are equally high on both \(abs(large.height - large.scroll - small.height + small.scroll) < 4 ? "ok" : "WRONG")"
        store.preferences = usual

        // An alarm that waited for more than an hour while LimitBell was closed does not ring, but the panel tells about it.
        let late = [("Old alarm", -7200.0), ("Recent alarm", -600), ("Old snooze", -10800)].map { CustomAlarm(label: $0.0, date: Date(timeIntervalSinceNow: $0.1)) }
        store.preferences.customAlarms = late
        let lateAlarms = late.map { PlannedAlarm(id: "custom.\($0.id.uuidString)", title: $0.label, body: "", fireDate: $0.date) }
        defaults.set(try? JSONEncoder().encode(Array(lateAlarms.prefix(2))), forKey: "ringingAlarms")
        defaults.set(try? JSONEncoder().encode([lateAlarms[2].snoozed(until: lateAlarms[2].fireDate)]), forKey: "snoozedAlarms")
        let afterLongTime = restart()
        let missesOld = afterLongTime.ringing.map(\.title) == ["Recent alarm"] && afterLongTime.missed.map(\.title) == ["Old snooze", "Old alarm"] && afterLongTime.snoozed.isEmpty
        afterLongTime.ringing.forEach(afterLongTime.stop)
        capture(PanelView(afterLongTime), folder.appending(path: "panel-missed.png"))
        let missedAgain = restart()
        let staysMissed = missedAgain.ringing.isEmpty && missedAgain.missed == afterLongTime.missed && missedAgain.missed.count == 2
        missedAgain.missed.forEach(missedAgain.dismissMissed)
        let dismissed = missedAgain.missed.isEmpty && restart().missed.isEmpty
        // The clock was set back in the meantime, so the times are in the future again.
        let early = Date(timeIntervalSinceNow: 3000)
        defaults.set(try? JSONEncoder().encode([PlannedAlarm(id: lateAlarms[0].id, title: "Rang before", body: "", fireDate: early)]), forKey: "ringingAlarms")
        defaults.set(try? JSONEncoder().encode([lateAlarms[2].snoozed(until: early)]), forKey: "snoozedAlarms")
        let clockSetBack = restart()
        let ringsWithClockSetBack = clockSetBack.ringing.map(\.title) == ["Rang before"] && clockSetBack.snoozed.map(\.fireDate) == [early] && clockSetBack.missed.isEmpty
        clockSetBack.ringing.forEach(clockSetBack.stop)
        clockSetBack.snoozed.forEach(clockSetBack.cancelSnooze)

        // Snooze silences the alarm and rings it again, also when the app starts again in between.
        let snoozedAlarm = CustomAlarm(label: "Snoozed alarm", date: Date(timeIntervalSinceNow: 1), note: "Call back")
        store.preferences.customAlarms = [snoozedAlarm]
        RunLoop.main.run(until: snoozedAlarm.date + 0.2)
        store.refresh()
        let rangFirst = isRinging(snoozedAlarm.id)
        RunLoop.main.run(until: .now + 0.6)
        click(snooze: true)
        var planned = store.snoozed.first
        let snoozes = rangFirst && isQuiet() && store.snoozed.count == 1 && planned.map { abs($0.fireDate.timeIntervalSinceNow - 600) < 5 } == true
        capture(PanelView(store), folder.appending(path: "panel-snoozed.png"))
        planned?.fireDate = Date(timeIntervalSinceNow: 1.5)
        defaults.set(try? JSONEncoder().encode([planned].compactMap { $0 }), forKey: "snoozedAlarms")
        let restartedStore = restart()
        let waits = restartedStore.ringing.isEmpty && restartedStore.snoozed.count == 1
        RunLoop.main.run(until: .now + 1.7)
        restartedStore.refresh()
        let ringsAgain = waits && restartedStore.ringing.map(\.title) == ["Snoozed alarm"] && restartedStore.ringing.map(\.body) == ["Call back"] && restartedStore.snoozed.isEmpty
        restartedStore.ringing.forEach(restartedStore.snooze)
        let snoozesTwice = restartedStore.ringing.isEmpty && restartedStore.snoozed.map(\.id) == ["snooze.custom.\(snoozedAlarm.id.uuidString)"]
        restartedStore.preferences.customAlarms = []
        let deletionCancels = restartedStore.snoozed.isEmpty
        store.snoozed.forEach(store.cancelSnooze)
        let cancels = store.snoozed.isEmpty && store.ringing.isEmpty

        // Settings that cannot be read are kept, also when the data folder cannot be written.
        let unreadable = Data(#"{"accounts":[{"provider":"unknown"}]}"#.utf8)
        func startWithUnreadable(_ folder: URL) -> AppStore {
            defaults.set(unreadable, forKey: "preferences")
            return start(folder)
        }
        func start(_ folder: URL) -> AppStore {
            let store = AppStore(defaults: defaults, dataDirectory: folder)
            store.notifications.isSchedulingEnabled = false
            store.areToolsEnabled = false
            store.preferences.accounts[0].folder = claude.path
            return store
        }
        let kept = root.appending(path: "kept"), blocked = claude.appending(path: "settings.json/blocked")
        let restarted = startWithUnreadable(kept)
        let copies = (try? FileManager.default.contentsOfDirectory(at: kept, includingPropertiesForKeys: nil)) ?? []
        let inFile = copies.count == 1 && (try? Data(contentsOf: copies[0])) == unreadable && defaults.data(forKey: "unreadablePreferences") == nil
        capture(PanelView(restarted), folder.appending(path: "panel-unreadable.png"))
        // The message comes back after a restart, until OK. The copy stays.
        let again = start(kept)
        let staysAfterRestart = again.keptSettings.map { URL(filePath: $0).lastPathComponent } == copies.first?.lastPathComponent
        again.dismissKeptSettings()
        let messageWorks = staysAfterRestart && again.keptSettings == nil && start(kept).keptSettings == nil
            && copies.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
        let withoutFile = startWithUnreadable(blocked)
        let inDefaults = defaults.data(forKey: "unreadablePreferences") == unreadable && withoutFile.keptSettings == ""
        capture(PanelView(withoutFile), folder.appending(path: "panel-unreadable-no-file.png"))
        let usageAlarms = usageAlarms(to: folder)
        let adjust = adjust(to: folder)
        let tasks = tasks(to: folder)
        let signIn = signIn(to: folder)
        let result = """
        menu bar: \(store.menuBarText ?? "nil"), the bell shows without text \(showsBell(nil) ? "ok" : "WRONG"), with text \(showsBell("26%") ? "ok" : "WRONG")
        rang: \(rang), window: \(window != nil), stopped: \(stopWorks), switched off: \(switchedOff)
        deleting stops the ringing: own alarm \(alarmStops), account \(accountStops), not for another alarm \(otherKeepsRinging)
        \(typing)
        \(snoozeLength)
        snooze: button silences it for 10 min \(snoozes), rings again after a restart \(ringsAgain), again and again \(snoozesTwice), deleting the alarm cancels it \(deletionCancels), cancel \(cancels)
        together: all ring \(allRing), a double-click stops one \(doubleClick), snoozes one, with the new length \(snoozesOne), deletes one \(deletesOne), an old notification stops no other \(oldNotification), all answered \(allAnswered)
        restart: the ringing alarms ring again \(ringAfterRestart), an answered one does not \(answeredStaysAnswered), after more than an hour they are shown as missed \(missesOld), until OK \(staysMissed), \(dismissed), they ring also if the clock was set back \(ringsWithClockSetBack ? "ok" : "WRONG")
        \(answers)
        a new alarm behind, in the window: Stop counts at once \(countsAtOnce ? "ok" : "WRONG"), a second click waits \(secondClickWaits ? "ok" : "WRONG"), Snooze stays in its place \(buttonsStay ? "ok" : "WRONG")
        \(behind)
        \(heights)
        \(typingDescription)
        \(undo)
        \(returnKey)
        \(lowerEdge)
        \(longText)
        \(usageAlarms)
        \(adjust)
        \(tasks)
        \(signIn)
        account removal works: \(removalWorks)
        unreadable settings kept in a file: \(inFile), or else in the defaults: \(inDefaults), new start: \(restarted.preferences.accounts.count == 1), message until OK: \(messageWorks), none on a normal start: \(store.keptSettings == nil)
        notifications authorized: \(store.notifications.isAuthorized), denied: \(store.notifications.isDenied)
        """
        try? Data((result + "\n").utf8).write(to: folder.appending(path: "result.txt"))
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult static func capture(_ panel: PanelView, _ url: URL) -> (height: CGFloat, scroll: CGFloat) {
        // As when the real panel opens.
        Task { await panel.store.notifications.updateStatus() }
        CheckTools.wait()
        return capture(Panel.width, url) { panel.content }
    }

    /// Returns the height of the picture, and of the part that scrolls.
    @discardableResult
    static func capture(_ width: CGFloat, _ url: URL, radius: CGFloat = 0, _ content: @escaping () -> Element) -> (height: CGFloat, scroll: CGFloat) {
        let host = Host(width: width, content: content)
        (host.fill, host.radius) = (radius == 0 ? .windowBackgroundColor : Ink.window, radius)
        host.render()
        let window = NSWindow(contentRect: NSRect(origin: .init(x: -5000, y: -5000), size: host.frame.size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        window.makeFirstResponder(nil)
        RunLoop.main.run(until: .now + 0.2)
        CheckTools.save(host, url)
        window.orderOut(nil)
        defer { host.end() }
        return (host.bounds.height, InputCheck.scrollHeight(in: host))
    }

    /// The bell is the part at the left, also next to a text.
    private static func showsBell(_ text: String?) -> Bool {
        MenuBarItem.picture("bell.badge", text).representations.allSatisfy { picture in
            guard let pixels = picture as? NSBitmapImageRep else { return false }
            let width = 14 * pixels.pixelsHigh / 18
            return (0..<width * pixels.pixelsHigh).count { (pixels.colorAt(x: $0 % width, y: $0 / width)?.alphaComponent ?? 0) > 0.5 } > width
        }
    }

    /// The other program draws it, with the state of this store.
    static func settings(_ store: AppStore, _ page: String, _ file: URL) {
        let window = SettingsWindow(store), end = Date(timeIntervalSinceNow: 20)
        window.open(arguments: ["-page", page, "-file", file.path] + (UserDefaults.standard.bool(forKey: "NSRequiresAquaSystemAppearance") ? ["-NSRequiresAquaSystemAppearance", "YES"] : []))
        while window.process != nil, Date() < end { RunLoop.main.run(until: .now + 0.05) }
    }
}
#endif
