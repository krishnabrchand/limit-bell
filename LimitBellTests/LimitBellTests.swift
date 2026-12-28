import Foundation
import Testing

let stockholm: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Stockholm")!
    return c
}()
func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    stockholm.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

@MainActor struct UsageTests {
    let t = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func parsesWindowsThatMayBeMissing() {
        let both = UsageSnapshot.parse(Data(#"{"captured_at":10,"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":100},"seven_day":{"used_percentage":41,"resets_at":200}}}"#.utf8))
        #expect(both?.fiveHour?.usedPercentage == 23.5)
        #expect(both?.weekly?.resetsAt == Date(timeIntervalSince1970: 200))
        let one = UsageSnapshot.parse(Data(#"{"captured_at":10,"rate_limits":{"seven_day":{"used_percentage":41,"resets_at":200}}}"#.utf8))
        #expect(one?.fiveHour == nil && one?.weekly != nil)
        #expect(UsageSnapshot.parse(Data(#"{"captured_at":10,"rate_limits":{}}"#.utf8)) == nil)
        #expect(UsageSnapshot.parse(Data("{".utf8)) == nil)
    }

    @Test func mergeIgnoresOldSessions() {
        let known = UsageSnapshot(capturedAt: t, fiveHour: .init(usedPercentage: 60, resetsAt: t + 9000), weekly: .init(usedPercentage: 40, resetsAt: t + 90000))
        let idle = UsageSnapshot(capturedAt: t + 5, fiveHour: .init(usedPercentage: 90, resetsAt: t - 9000), weekly: .init(usedPercentage: 30, resetsAt: t + 90000))
        let merged = known.merging(idle)
        #expect(merged.fiveHour == known.fiveHour)
        #expect(merged.weekly?.usedPercentage == 40)
        let next = known.merging(UsageSnapshot(capturedAt: t + 9100, fiveHour: .init(usedPercentage: 2, resetsAt: t + 27000), weekly: nil))
        #expect(next.fiveHour?.usedPercentage == 2)
        #expect(next.weekly == known.weekly)
    }

    @Test func countdown() {
        #expect(Format.countdown(to: t + 30, from: t) == "<1m")
        #expect(Format.countdown(to: t + 720, from: t) == "12m")
        #expect(Format.countdown(to: t + 8040, from: t) == "2h 14m")
        #expect(Format.countdown(to: t + 3 * 86400 + 4 * 3600, from: t) == "3d 4h")
    }
}

@MainActor struct AlarmTests {
    @Test func resetAlarmHonoursLeadTime() {
        let now = date(2026, 12, 25, 12, 0), reset = date(2026, 12, 25, 14, 0)
        func plan(_ minutes: Int, at: Date) -> [PlannedAlarm] {
            AlarmPlanner.plan(accounts: [Account(provider: .claude, fiveHourAlarm: .init(isEnabled: true, minutesBefore: minutes))],
                              reset: { _, kind in kind == .fiveHour ? reset : nil }, custom: [], now: at, calendar: stockholm)
        }
        #expect(plan(0, at: now).first?.fireDate == reset)
        #expect(plan(15, at: now).first?.fireDate == date(2026, 12, 25, 13, 45))
        #expect(plan(15, at: date(2026, 12, 25, 13, 50)).isEmpty)
    }

    @Test func customAlarmRepeats() {
        let now = date(2026, 12, 25, 12, 0) // Friday
        var alarm = CustomAlarm(date: date(2026, 12, 24, 9, 30))
        #expect(alarm.nextFire(after: now, calendar: stockholm) == nil)
        alarm.repeats = .daily
        #expect(alarm.nextFire(after: now, calendar: stockholm) == date(2026, 12, 26, 9, 30))
        alarm.repeats = .weekly
        #expect(alarm.nextFire(after: now, calendar: stockholm) == date(2026, 12, 31, 9, 30))
        alarm.isEnabled = false
        #expect(alarm.nextFire(after: now, calendar: stockholm) == nil)
    }

    @Test func manualWeeklyKeepsClockTimeAcrossDST() {
        var manual = ManualTimes()
        manual.weeklyEnabled = true
        manual.weekday = 2; manual.hour = 9; manual.minute = 0
        // Clocks change on Sunday 28 March 2027.
        #expect(manual.reset(.weekly, now: date(2027, 3, 26, 12, 0), calendar: stockholm) == date(2027, 3, 29, 9, 0))
        #expect(manual.reset(.fiveHour, now: .now, calendar: stockholm) == nil)
        #expect(ManualTimes.nextOccurrence(ofTimeIn: date(2020, 1, 1, 1, 15), after: date(2026, 12, 25, 23, 0), calendar: stockholm) == date(2026, 12, 26, 1, 15))
    }
}

@MainActor struct DescriptionTests {
    /// Written by the version before alarms had a description. A failure here would lose all accounts and alarms.
    static let old = #"{"accounts":[{"fiveHourAlarm":{"isEnabled":false,"minutesBefore":0},"id":"00000000-0000-0000-0000-000000000001","isAutomatic":true,"manual":{"fiveHourEnabled":false,"fiveHourReset":-63114076800,"hour":9,"minute":0,"weekday":2,"weeklyEnabled":false},"name":"Work","provider":"claude","showsInMenuBar":true,"weeklyAlarm":{"isEnabled":true,"minutesBefore":1590}},{"fiveHourAlarm":{"isEnabled":false,"minutesBefore":0},"folder":"~\/.codex-work","id":"00000000-0000-0000-0000-000000000002","isAutomatic":true,"manual":{"fiveHourEnabled":false,"fiveHourReset":-63114076800,"hour":9,"minute":0,"weekday":2,"weeklyEnabled":false},"name":"","provider":"codex","showsInMenuBar":false,"weeklyAlarm":{"isEnabled":false,"minutesBefore":0}}],"customAlarms":[{"date":820000000,"id":"00000000-0000-0000-0000-000000000003","isEnabled":true,"label":"Weekly report","repeats":"weekly"},{"date":820003600,"id":"00000000-0000-0000-0000-000000000004","isEnabled":false,"label":"","repeats":"never"}],"menuBarStyle":"percent","ringUntilStopped":false,"soundName":"Ping"}"#

    @Test func loadsAlarmsSavedWithoutADescription() throws {
        let p = try JSONDecoder().decode(Preferences.self, from: Data(Self.old.utf8))
        #expect(p.accounts.map(\.title) == ["Claude – Work", "Codex"])
        #expect(p.accounts[0].weeklyAlarm == ResetAlarm(isEnabled: true, minutesBefore: 1590))
        #expect(p.accounts[1].folder == "~/.codex-work")
        #expect(p.customAlarms.map(\.label) == ["Weekly report", ""])
        #expect(p.customAlarms.map(\.isEnabled) == [true, false])
        #expect(p.customAlarms[0].repeats == .weekly && p.customAlarms[0].date == Date(timeIntervalSinceReferenceDate: 820000000))
        #expect(p.customAlarms.allSatisfy { $0.note == nil })
        #expect(p.soundName == "Ping")
    }

    @Test func descriptionSurvivesSaveAndLoad() throws {
        var p = Preferences()
        p.customAlarms = [CustomAlarm(label: "Weekly report", date: date(2026, 12, 25, 14, 0), note: "Line one\nLine “two” 🙂"), CustomAlarm(date: date(2026, 12, 25, 15, 0))]
        let loaded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
        #expect(loaded == p)
        #expect(loaded.customAlarms.map(\.note) == ["Line one\nLine “two” 🙂", nil])
    }

    func body(_ note: String?) -> String? {
        let alarm = CustomAlarm(label: "Weekly report", date: date(2026, 12, 25, 14, 0), note: note)
        return AlarmPlanner.plan(accounts: [], reset: { _, _ in nil }, custom: [alarm], now: date(2026, 12, 25, 12, 0), calendar: stockholm).first?.body
    }

    @Test func plannedAlarmShowsTheDescription() {
        #expect(body("Send it to the team") == "Send it to the team")
        #expect(body("  First line\nSecond line \n") == "First line\nSecond line")
    }

    @Test(arguments: [nil, "", "   ", " \n\t "]) func blankDescriptionKeepsTheUsualText(note: String?) {
        #expect(body(note) == "LimitBell alarm")
    }
}

@MainActor struct SnoozeTests {
    let now = date(2026, 12, 25, 14, 0)

    @Test func ringsOnceMoreAndKeepsTheOwner() throws {
        let alarm = CustomAlarm(label: "Weekly report", date: now, repeats: .daily, note: "Send it")
        let planned = try #require(AlarmPlanner.plan(accounts: [], reset: { _, _ in nil }, custom: [alarm], now: now - 60, calendar: stockholm).first)
        let again = planned.snoozed(until: now + 600)
        #expect(again == PlannedAlarm(id: "snooze.custom.\(alarm.id.uuidString)", title: "Weekly report", body: "Send it", fireDate: now + 600))
        // Not a daily alarm of its own, and a second snooze replaces the first one.
        #expect(again.repeatComponents == nil)
        #expect(again.snoozed(until: now + 1200).id == again.id)
        #expect(try JSONDecoder().decode([PlannedAlarm].self, from: JSONEncoder().encode([again])) == [again])
    }

    /// "Resets in 10m" is wrong when the alarm rings again later.
    @Test(arguments: [(10, "Claude: 5-hour limit"), (0, "Claude: 5-hour limit reset")]) func titleStaysTrue(lead: Int, title: String) throws {
        var account = Account(provider: .claude)
        account.fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: lead)
        let planned = try #require(AlarmPlanner.plan(accounts: [account], reset: { $1 == .fiveHour ? now + 3600 : nil }, custom: [], now: now, calendar: stockholm).first)
        #expect(planned.title == (lead == 0 ? title : "Claude: 5-hour limit resets in 10m"))
        let again = planned.snoozed(until: now + 7200)
        #expect(again.title == title && again.body == planned.body)
        #expect(again.snoozed(until: now + 9000).title == title)
    }

    @Test func lengthIsSavedAndStaysInRange() throws {
        func load(_ json: String) throws -> Int { try JSONDecoder().decode(Preferences.self, from: Data(json.utf8)).snoozeMinutes }
        #expect(try load(DescriptionTests.old) == 10)
        #expect(try load(#"{"snoozeMinutes":0}"#) == 1)
        #expect(try load(#"{"snoozeMinutes":9000}"#) == 300)
        // Every bad value falls back for itself only.
        for bad in ["99999999999999999999", "10.5", #""10""#, "true", "null", "[]", "{}"] {
            let json = DescriptionTests.old.dropLast() + #","snoozeMinutes":\#(bad)}"#
            let p = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
            #expect(p.snoozeMinutes == 10 && p.accounts.count == 2 && p.customAlarms.count == 2 && p.soundName == "Ping", "\(bad)")
        }
        for (good, bad) in [(#""soundName":"Ping""#, #""soundName":5"#), (#""ringUntilStopped":false"#, #""ringUntilStopped":"yes""#), (#""menuBarStyle":"percent""#, #""menuBarStyle":"new""#)] {
            #expect(DescriptionTests.old.contains(good))
            let p = try JSONDecoder().decode(Preferences.self, from: Data(DescriptionTests.old.replacingOccurrences(of: good, with: bad).utf8))
            #expect(p.accounts.count == 2 && p.customAlarms.count == 2 && p.ringUntilStopped == false && p.menuBarStyle == .percent, "\(bad)")
            #expect(p.soundName == (bad.contains("soundName") ? "Glass" : "Ping"))
        }
        var p = Preferences()
        p.snoozeMinutes = 25
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p)) == p)
    }
}

@MainActor struct ActiveAlarmsTests {
    let now = date(2026, 12, 25, 14, 0)
    let owners = [UUID(), UUID(), UUID()]

    func alarm(_ i: Int, _ prefix: String = "custom", at seconds: Double = 0) -> PlannedAlarm {
        PlannedAlarm(id: "\(prefix).\(owners[i].uuidString)", title: "Alarm \(i)", body: "", fireDate: now + seconds)
    }
    /// What the app does at each check.
    func check(_ alarms: inout ActiveAlarms, at seconds: Double, plan: [PlannedAlarm] = []) {
        alarms.keepOnly(owners: owners)
        for due in alarms.takeDue(now: now + seconds) { alarms.ring(due) }
        alarms.replan(plan)
    }

    @Test func everyAlarmStaysUntilItIsAnswered() {
        var a = ActiveAlarms()
        a.replan([alarm(0), alarm(1), alarm(2, at: 60)])
        check(&a, at: 1, plan: [alarm(2, at: 60)])
        #expect(a.ringing == [alarm(0), alarm(1)])
        // A later one waits behind them, and nothing rings twice.
        check(&a, at: 61)
        check(&a, at: 66)
        #expect(a.ringing == [alarm(0), alarm(1), alarm(2, at: 60)])
        a.stop(alarm(1), now: now + 70)
        #expect(a.ringing == [alarm(0), alarm(2, at: 60)])
        a.stop(alarm(0), now: now + 71)
        a.stop(alarm(2), now: now + 72)
        #expect(a.ringing.isEmpty && a.snoozed.isEmpty)
    }

    @Test func snoozedAlarmAndRingingAlarmDoNotReplaceEachOther() {
        var a = ActiveAlarms()
        a.ring(alarm(0))
        a.snooze(alarm(0), until: now + 600, now: now)
        a.ring(alarm(1))
        check(&a, at: 601)
        #expect(a.ringing.map(\.title) == ["Alarm 1", "Alarm 0"])
        #expect(a.snoozed.isEmpty)
        // The other way round: a new alarm comes while the snoozed one rings.
        a.stop(alarm(1), now: now + 602)
        a.ring(alarm(2))
        #expect(a.ringing.map(\.title) == ["Alarm 0", "Alarm 2"])
        a.snooze(a.ringing[0], until: now + 1200, now: now + 603)
        #expect(a.ringing == [alarm(2)] && a.snoozed.map(\.title) == ["Alarm 0"])
    }

    @Test func deletingAnOwnerRemovesOnlyItsAlarms() {
        var a = ActiveAlarms(snoozed: [alarm(0, "snooze.custom", at: 600), alarm(1, "snooze.custom", at: 600)])
        a.replan([alarm(0, at: 60), alarm(1, at: 60)])
        a.ring(alarm(0)); a.ring(alarm(1))
        a.keepOnly(owners: [owners[1]])
        #expect(a.ringing == [alarm(1)])
        #expect(a.snoozed.map(\.title) == ["Alarm 1"])
        #expect(a.plan.map(\.title) == ["Alarm 1", "Alarm 1"])
    }

    /// The app looks every few seconds, so a snooze can be due and not ring yet.
    @Test func cancelAndNewSnoozeWorkWhenItIsDue() {
        let due = alarm(0, "snooze.custom", at: 600)
        var a = ActiveAlarms(snoozed: [due])
        a.replan([])
        #expect(a.plan == [due])
        var cancelled = a
        cancelled.cancelSnooze(due)
        check(&cancelled, at: 603)
        #expect(cancelled.ringing.isEmpty && cancelled.snoozed.isEmpty && cancelled.plan.isEmpty)
        a.snooze(due, until: now + 1203, now: now + 603)
        check(&a, at: 604)
        #expect(a.ringing.isEmpty && a.snoozed.map(\.fireDate) == [now + 1203])
        check(&a, at: 1204)
        #expect(a.ringing.count == 1 && a.snoozed.isEmpty)
    }

    /// macOS can show the notification before the app sees that the alarm is due.
    @Test(arguments: [false, true]) func anAnswerOnTheNotificationIsForItsOwnAlarmOnly(snoozes: Bool) {
        var a = ActiveAlarms()
        a.ring(alarm(1))
        a.replan([alarm(0, "reset", at: 10)])
        if snoozes { a.snooze(alarm(0, "reset"), until: now + 611, now: now + 11) } else { a.stop(alarm(0, "reset"), now: now + 11) }
        // The same reset, reported a few seconds later.
        check(&a, at: 12, plan: [alarm(0, "reset", at: 15)])
        check(&a, at: 20)
        #expect(a.ringing == [alarm(1)])
        #expect(a.snoozed.count == (snoozes ? 1 : 0))
    }

    /// Stop today must not remove tomorrow.
    @Test func stopKeepsTheNextRepeat() {
        var a = ActiveAlarms()
        a.ring(alarm(0))
        a.replan([alarm(0, at: 86400)])
        a.stop(alarm(0), now: now + 5)
        #expect(a.plan == [alarm(0, at: 86400)])
    }

    /// LimitBell can close while alarms ring. A one-time alarm is then already off, so only the saved lists know it.
    @Test func ringingAlarmsRingAgainAfterARestart() throws {
        var a = ActiveAlarms()
        a.replan([alarm(0), alarm(1, at: 5)])
        check(&a, at: 6)
        a.snooze(alarm(1, at: 5), until: now + 606, now: now + 6)
        a.miss(alarm(2, at: -9000))
        let saved = try [a.ringing, a.snoozed, a.missed].map { try JSONDecoder().decode([PlannedAlarm].self, from: JSONEncoder().encode($0)) }
        var b = ActiveAlarms(ringing: saved[0], snoozed: saved[1], missed: saved[2])
        #expect(b.ringing.isEmpty)
        check(&b, at: 60)
        #expect(b.ringing == [alarm(0)] && b.snoozed.map(\.title) == ["Alarm 1"] && b.missed == [alarm(2, at: -9000)])
        // It rings only once, and an answer is final.
        check(&b, at: 65)
        b.stop(alarm(0), now: now + 70)
        check(&b, at: 75)
        #expect(b.ringing.isEmpty)
        b.dismissMissed(alarm(2, at: -9000))
        #expect(b.missed.isEmpty)
        b.miss(alarm(2))
        b.keepOnly(owners: [owners[0]])
        #expect(b.missed.isEmpty)
    }

    /// A reset alarm that rang before the restart must not ring twice when the tool reports the same reset again.
    @Test func resetAlarmRingsOnceAfterARestart() {
        var a = ActiveAlarms(ringing: [alarm(0, "reset")])
        check(&a, at: 10, plan: [alarm(0, "reset", at: 20)])
        a.stop(a.ringing[0], now: now + 11)
        check(&a, at: 21, plan: [alarm(0, "reset", at: 20)])
        #expect(a.ringing.isEmpty)
    }

    /// While LimitBell was closed, the clock was set back by an hour. So the times of the saved alarms are in the future again.
    @Test func ringingAlarmsRingAgainWhenTheClockWasSetBack() {
        let ringing = [alarm(0, at: 3600), alarm(1, "reset", at: 3601)], snoozed = [alarm(2, "snooze.custom", at: 4200)]
        // The tool still reports the same reset, a few seconds later.
        let plan = [alarm(1, "reset", at: 3605)]
        var a = ActiveAlarms(ringing: ringing, snoozed: snoozed)
        check(&a, at: 0, plan: plan)
        #expect(a.ringing == ringing && a.snoozed == snoozed && a.plan == snoozed)
        // Also after a second restart, and an answer is final.
        a = ActiveAlarms(ringing: a.ringing, snoozed: a.snoozed)
        check(&a, at: 5, plan: plan)
        #expect(a.ringing == ringing)
        ringing.forEach { a.stop($0, now: now + 10) }
        for seconds in [15.0, 3603, 3606, 3700] {
            check(&a, at: seconds, plan: seconds < 3605 ? plan : [])
            #expect(a.ringing.isEmpty && a.snoozed == snoozed, "\(seconds)")
        }
        // The snooze keeps its own time.
        check(&a, at: 4200)
        #expect(a.ringing == snoozed && a.snoozed.isEmpty)
    }

    /// macOS can still show the notification of an alarm that rang before the restart.
    @Test func anAnswerBeforeTheFirstCheckIsFinalWhenTheClockWasSetBack() {
        let reset = alarm(0, "reset", at: 3600)
        var a = ActiveAlarms(ringing: [reset, alarm(1, at: 3600)])
        a.stop(reset, now: now)
        for seconds in [1.0, 3601] { check(&a, at: seconds, plan: seconds < 3600 ? [reset] : []) }
        #expect(a.ringing == [alarm(1, at: 3600)])
    }

    @Test(arguments: [("custom", "snooze.custom"), ("snooze.custom", "custom")]) func aRepeatingAlarmIsListedOnce(first: String, second: String) {
        var a = ActiveAlarms()
        a.ring(alarm(0, first))
        a.ring(alarm(1))
        a.ring(alarm(0, second, at: 86400))
        #expect(a.ringing == [alarm(0, second, at: 86400), alarm(1)])
        a.stop(a.ringing[0], now: now + 86401)
        #expect(a.ringing == [alarm(1)])
        // Its own alarm is never the same as the one of another owner.
        a.ring(alarm(2, second))
        #expect(a.ringing.count == 2)
        a.miss(alarm(0, first)); a.miss(alarm(0, second, at: 86400))
        #expect(a.missed == [alarm(0, second, at: 86400)])
    }

    /// After sleep, several alarms are due at the same check. The plan is not in the order of time.
    @Test func theOneThatHasWaitedLongestComesFirst() {
        var a = ActiveAlarms(snoozed: [alarm(2, "snooze.custom", at: 30)])
        a.replan([alarm(0, at: 60), alarm(1, at: 10)])
        check(&a, at: 100)
        #expect(a.ringing.map(\.title) == ["Alarm 1", "Alarm 2", "Alarm 0"])
    }

    @Test func aFastSecondAnswerIsIgnored() {
        let row = AlarmRow(.ringing, alarm(0))
        var pause = AnswerPause(rows: [row])
        #expect(pause.allowsAnswer(in: row, uptime: 0, isRepeatedKey: false))
        #expect(!pause.allowsAnswer(in: row, uptime: 0, isRepeatedKey: true))
        pause.begin(uptime: 100)
        #expect(!pause.allowsAnswer(in: row, uptime: 100.4, isRepeatedKey: false))
        #expect(pause.allowsAnswer(in: row, uptime: 100.6, isRepeatedKey: false))
        #expect(!pause.allowsAnswer(in: row, uptime: 110, isRepeatedKey: true))
    }

    /// A new alarm must not block a click on the ones above it, but nothing may move under the pointer and be answered by mistake.
    @Test func onlyNewAndMovedRowsWait() {
        var a = ActiveAlarms(snoozed: [alarm(2, "snooze.custom", at: 600)], missed: [alarm(1, at: -9000)])
        var pause = AnswerPause(rows: a.rows)
        /// The rows that react to a click at this time.
        func ready(_ time: Double) -> [AlarmRow] { a.rows.filter { pause.allowsAnswer(in: $0, uptime: time, isRepeatedKey: false) } }
        #expect(a.rows.map(\.kind) == [.missed, .snoozed] && ready(0) == a.rows)
        a.ring(alarm(0)); pause.place(a.rows, uptime: 100)
        #expect(ready(100.4).isEmpty && ready(100.6) == a.rows)
        // The first one keeps its place, all others move down.
        a.ring(alarm(1)); pause.place(a.rows, uptime: 200)
        #expect(ready(200.1) == [AlarmRow(.ringing, alarm(0))] && ready(200.6) == a.rows)
        // The same rows once more, or the same alarm at its next time, change nothing on the screen.
        a.ring(alarm(0, at: 86400)); pause.place(a.rows, uptime: 300)
        #expect(ready(300.1) == a.rows)
        // The first one goes, so the second one takes its place.
        a.stop(alarm(0), now: now); pause.place(a.rows, uptime: 400)
        #expect(ready(400.1).isEmpty && ready(400.6) == a.rows)
    }

    @Test func thePanelShowsThreeBannersAndThenALine() {
        var a = ActiveAlarms()
        let many = (0..<5).map { PlannedAlarm(id: "custom.\($0)", title: "\($0)", body: "", fireDate: now) }
        many.prefix(3).forEach { a.ring($0) }
        let three = a.rows
        a.ring(many[3])
        #expect(three.count == 3 && a.rows == three + [AlarmRow(.more)])
        a.ring(many[4])
        #expect(a.rows == three + [AlarmRow(.more)])
    }

    @Test func textsForTheMenuBarAndTheWindow() {
        #expect(Format.waiting(1) == "1 more alarm is waiting" && Format.waiting(3) == "3 more alarms are waiting")
        #expect(Format.shortened("Weekly report") == "Weekly report")
        #expect(Format.shortened(String(repeating: "a", count: 31)) == String(repeating: "a", count: 29) + "…")
    }
}

@MainActor struct BridgeTests {
    /// Uses a folder with a space and an apostrophe, never the real Claude settings.
    func makeBridge(settings: String?) throws -> StatusLineBridge {
        let root = FileManager.default.temporaryDirectory.appending(path: "Limit Bell's \(UUID().uuidString)")
        let bridge = StatusLineBridge(claudeDirectory: root.appending(path: "claude"), dataDirectory: root.appending(path: "App Data"))
        try FileManager.default.createDirectory(at: bridge.claudeDirectory, withIntermediateDirectories: true)
        if let settings { try Data(settings.utf8).write(to: bridge.settingsURL) }
        return bridge
    }
    func settings(_ b: StatusLineBridge) throws -> NSDictionary {
        try JSONSerialization.jsonObject(with: Data(contentsOf: b.settingsURL)) as! NSDictionary
    }
    /// Runs the command from settings.json the way Claude Code does.
    func run(_ b: StatusLineBridge, input: String) throws -> String {
        let command = (try settings(b)["statusLine"] as! NSDictionary)["command"] as! String
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", command]
        p.environment = ["LC_ALL": "sv_SE.UTF-8", "PATH": "/usr/bin:/bin"]
        p.standardInput = stdin; p.standardOutput = stdout
        try p.run()
        // A script that hangs fails the test quickly.
        let watchdog = DispatchWorkItem { p.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: watchdog)
        defer { watchdog.cancel() }
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let out = stdout.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        return String(decoding: out, as: UTF8.self)
    }
    let input = #"{"cwd":"/secret","context_window":{"used_percentage":null},"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1738425600},"seven_day":{"used_percentage":41.2,"resets_at":1738857600}}}"#

    @Test func connectRunDisconnect() throws {
        let original = #"{"theme":"dark","url":"https://a/b"}"#
        let b = try makeBridge(settings: original)
        #expect(b.status == .notConnected)
        try b.connect()
        try b.connect()
        #expect(b.status == .connected)
        let backups = try FileManager.default.contentsOfDirectory(atPath: b.claudeDirectory.path).filter { $0.hasSuffix(".bak") }
        #expect(backups.count == 1)

        #expect(try run(b, input: input) == "5h 24%  week 41%\n")
        let saved = try Data(contentsOf: b.usageURL)
        #expect(UsageSnapshot.parse(saved)?.fiveHour?.usedPercentage == 23.5)
        #expect(!String(decoding: saved, as: UTF8.self).contains("secret"))

        // A session without limits must not erase the last report.
        #expect(try run(b, input: #"{"cwd":"/x"}"#) == "")
        #expect(try Data(contentsOf: b.usageURL) == saved)

        try b.disconnect()
        #expect(try settings(b) == JSONSerialization.jsonObject(with: Data(original.utf8)) as! NSDictionary)
    }

    @Test func keepsExistingStatusLine() throws {
        let original = #"{"statusLine":{"type":"command","command":"printf 'mine:'; wc -c | tr -d ' '","padding":2}}"#
        let b = try makeBridge(settings: original)
        #expect(b.otherCommand?.hasPrefix("printf") == true)
        try b.connect()
        #expect((try settings(b)["statusLine"] as! NSDictionary)["padding"] as? Int == 2)
        #expect(try run(b, input: input) == "mine:\(input.utf8.count)\n")
        #expect(FileManager.default.fileExists(atPath: b.usageURL.path))
        try b.disconnect()
        #expect(try settings(b) == JSONSerialization.jsonObject(with: Data(original.utf8)) as! NSDictionary)
    }

    @Test func neverRunsInsideItself() throws {
        let b = try makeBridge(settings: "{}")
        try b.connect()
        try Data((b.command + "\n").utf8).write(to: b.dataDirectory.appending(path: "previous-command"))
        #expect(try run(b, input: input) == "")
    }

    @Test func leavesBrokenSettingsAlone() throws {
        let b = try makeBridge(settings: "{ not json")
        #expect(b.status == .unreadableSettings)
        #expect(throws: (any Error).self) { try b.connect() }
        #expect(try String(contentsOf: b.settingsURL, encoding: .utf8) == "{ not json")
    }
}
