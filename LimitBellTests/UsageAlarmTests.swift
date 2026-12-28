import Foundation
import Testing

/// Reads numbers one after the other, as the app does, and tells what starts to ring.
private struct Reader {
    var preferences: Preferences
    var watch = UsageWatch()
    var alarms = ActiveAlarms()
    var usage: [UUID: UsageSnapshot] = [:]
    var now = date(2026, 12, 28, 15, 0)
    var reset: Date? = date(2026, 12, 28, 17, 45)
    var account: Account { preferences.accounts[0] }

    init(_ levels: [Int], weekly: [Int] = [], used: Double? = 0) {
        preferences = Preferences()
        preferences.accounts[0].name = "Work"
        preferences.accounts[0][levels: .fiveHour] = UsageLevels(levels)
        preferences.accounts[0][levels: .weekly] = UsageLevels(weekly)
        if let used { _ = read(used) }
    }

    /// The titles of the alarms that start to ring.
    mutating func read(_ used: Double, weekly: Double? = nil, age: TimeInterval = 0) -> [String] {
        let report = UsageSnapshot(capturedAt: now - age, fiveHour: UsageWindow(usedPercentage: used, resetsAt: reset),
                                   weekly: weekly.map { UsageWindow(usedPercentage: $0, resetsAt: date(2026, 12, 31, 9, 0)) })
        return read(report, shown: report)
    }

    mutating func read(_ report: UsageSnapshot, shown: UsageSnapshot) -> [String] {
        let reading = watch.read(report, shown: shown, of: account, in: preferences, now: now)
        usage[account.id] = shown
        alarms.update(with: reading)
        reading.reached.forEach { alarms.ring($0) }
        return reading.reached.map(\.title)
    }

    mutating func set(_ levels: [Int]) {
        let old = preferences
        preferences.accounts[0][levels: .fiveHour] = UsageLevels(levels)
        watch.levelsChanged(from: old, to: preferences, shown: usage, now: now)
        alarms.drop { [preferences] in !preferences.wants($0) }
    }

    /// Five hours later, in the next period.
    mutating func nextPeriod() {
        now += 5 * 3600
        reset = reset.map { $0 + 5 * 3600 }
    }

    mutating func restart() throws {
        watch = try JSONDecoder().decode(UsageWatch.self, from: JSONEncoder().encode(watch))
        watch.begin(with: usage)
        alarms = ActiveAlarms(ringing: alarms.ringing, snoozed: alarms.snoozed, missed: alarms.missed)
    }
}

private func at(_ percent: Int) -> [String] { ["Work: 5-hour limit at \(percent)%"] }

@Suite struct UsageLevelTests {
    @Test func levelsAreSortedWithoutDoublesAndLimited() {
        #expect(UsageLevels([60, 40, 35, 40, 0, 101, -5, 100, 1]).percentages == [1, 35, 40, 60, 100])
        #expect(UsageLevels(Array(1...100)).percentages.count == 10)
    }

    @Test func aNumberChangesOnlyToAPossibleOne() {
        let levels = UsageLevels([40, 41, 100])
        #expect(levels.replacing(40, with: 55).percentages == [41, 55, 100])
        #expect(levels.replacing(40, with: 41) == levels && levels.replacing(100, with: 101) == levels && levels.replacing(40, with: 0) == levels)
    }

    @Test func aNewLevelCanStillRing() {
        #expect(UsageLevels().suggestion(above: 30) == 50)
        #expect(UsageLevels([50, 60]).suggestion(above: 30) == 70)
        #expect(UsageLevels([80]).suggestion(above: 76) == 90)
        #expect(UsageLevels([100]).suggestion(above: 95) == 96)
        // Nothing can ring any more, or the list is full.
        #expect(UsageLevels([50]).suggestion(above: 100) == 60)
        #expect(UsageLevels(Array(1...10)).suggestion(above: 0) == nil)
    }

    @Test func savedLevelsLoadAgainAndOldAccountsHaveNone() throws {
        var preferences = Preferences()
        preferences.accounts[0][levels: .fiveHour] = UsageLevels([40, 60])
        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(Preferences.self, from: data) == preferences)
        preferences.accounts[0][levels: .fiveHour] = UsageLevels()
        let without = try #require(String(data: JSONEncoder().encode(preferences), encoding: .utf8))
        #expect(!without.contains("Levels"))
        #expect(try JSONDecoder().decode(Preferences.self, from: Data(without.utf8)).accounts[0][levels: .weekly].percentages.isEmpty)
    }

    /// Whatever is in the list, the account with its alarms stays.
    @Test(arguments: [("null", []), ("\"forty\"", []), ("{\"a\":1}", []), ("7", []), ("[40,\"x\",null,60.5,[3],{},250,-1,20]", [20, 40])] as [(String, [Int])])
    func aDamagedListFallsBackAlone(_ list: String, _ expected: [Int]) throws {
        var preferences = Preferences()
        preferences.accounts[0].name = "Work"
        preferences.accounts[0].weeklyAlarm = ResetAlarm(isEnabled: true, minutesBefore: 30)
        preferences.accounts[0][levels: .fiveHour] = UsageLevels([11])
        preferences.accounts[0][levels: .weekly] = UsageLevels([90])
        let saved = try #require(String(data: JSONEncoder().encode(preferences), encoding: .utf8))
        #expect(saved.contains("[11]"))
        let loaded = try JSONDecoder().decode(Preferences.self, from: Data(saved.replacing("[11]", with: list).utf8))
        preferences.accounts[0][levels: .fiveHour] = UsageLevels(expected)
        #expect(loaded.accounts[0][levels: .fiveHour].percentages == expected)
        #expect(loaded.accounts[0].weeklyAlarm == preferences.accounts[0].weeklyAlarm && loaded.accounts[0][levels: .weekly].percentages == [90])
        #expect(loaded.accounts[0].name == "Work" && loaded.accounts[0].id == preferences.accounts[0].id)
    }

    @Test func onlyLimitsWithRealNumbersHaveUsageAlarms() {
        func kinds(_ account: Account) -> [LimitKind] {
            var preferences = Preferences()
            preferences.accounts = [account]
            return LimitKind.allCases.filter { preferences.allowsUsageAlarms(account, $0) }
        }
        #expect(kinds(Account(provider: .claude)) == [.fiveHour, .weekly] && kinds(Account(provider: .codex)) == [.fiveHour, .weekly])
        #expect(kinds(Account(provider: .claude, limits: .weeklyOnly)) == [.weekly])
        #expect(kinds(Account(provider: .claude, limits: .noLimits)).isEmpty)
        #expect(kinds(Account(provider: .claude, isAutomatic: false)).isEmpty)
        #expect(kinds(Account(provider: .gemini)).isEmpty)
        // The second account in the same folder only repeats the numbers of the first one.
        var preferences = Preferences()
        preferences.accounts = [Account(provider: .claude), Account(provider: .claude, name: "Two")]
        #expect(preferences.allowsUsageAlarms(preferences.accounts[0], .weekly) && !preferences.allowsUsageAlarms(preferences.accounts[1], .weekly))
    }
}

@Suite struct UsageWatchTests {
    @Test func aLevelRingsOnceInEachPeriod() {
        var reader = Reader([40])
        #expect(reader.read(39.4) == [])
        // Compared with the number that the user sees.
        #expect(reader.read(39.5) == at(40))
        #expect(reader.read(41) == [] && reader.read(80) == [])
        reader.nextPeriod()
        #expect(reader.read(12) == [] && reader.read(44) == at(44) && reader.read(45) == [])
    }

    @Test func theTextTellsTheUsageAndTheReset() throws {
        var reader = Reader([40], weekly: [50])
        _ = reader.read(40, weekly: 20)
        let alarm = try #require(reader.alarms.ringing.first)
        #expect(alarm.title == "Work: 5-hour limit at 40%")
        let time = date(2026, 12, 28, 17, 45).formatted(date: .omitted, time: .shortened)
        // The tests can run in any time zone.
        if Calendar.current.isDate(date(2026, 12, 28, 17, 45), inSameDayAs: reader.now) { #expect(alarm.body == "Resets at \(time), in 2h 45m.") }
        #expect(reader.read(41, weekly: 55) == ["Work: Weekly limit at 55%"])
        #expect(reader.alarms.ringing.count == 2 && reader.alarms.ringing[1].body == "Resets \(Format.moment(date(2026, 12, 31, 9, 0), now: reader.now)), in 2d 18h.")
        #expect(UsageAlarm.body(reset: nil, now: reader.now) == "The reset time is not known yet.")
    }

    @Test func accountsWithTheSameNameGetTheProvider() {
        var preferences = Preferences()
        preferences.accounts = [Account(provider: .claude, name: "Work"), Account(provider: .codex, name: "Work"), Account(provider: .chatGPT)]
        #expect(preferences.accounts.map(preferences.alarmName) == ["Claude – Work", "Codex – Work", "ChatGPT"])
    }

    @Test func aJumpOverSeveralLevelsRingsOnce() {
        var reader = Reader([35, 40, 60], used: 30)
        #expect(reader.read(65) == at(65) && reader.read(66) == [])
        #expect(reader.alarms.ringing.map(\.level) == [60])
    }

    @Test func aHigherLevelReplacesTheOlderAlarm() {
        var reader = Reader([40, 60, 80])
        _ = reader.read(40)
        #expect(reader.read(61) == at(61) && reader.alarms.ringing.map(\.title) == at(61))
        // Also while the older one is snoozed: it must not ring again.
        reader.alarms.snooze(reader.alarms.ringing[0], until: reader.now + 600, now: reader.now)
        #expect(reader.alarms.snoozed.count == 1)
        #expect(reader.read(85) == at(85) && reader.alarms.ringing.map(\.title) == at(85) && reader.alarms.snoozed.isEmpty)
        reader.alarms.replan([])
        #expect(reader.alarms.takeDue(now: reader.now + 700).isEmpty)
    }

    @Test func aSnoozedAlarmRingsAgainWithTheNewestNumber() {
        var reader = Reader([40, 60])
        _ = reader.read(40)
        reader.alarms.snooze(reader.alarms.ringing[0], until: reader.now + 600, now: reader.now)
        reader.now += 300
        #expect(reader.read(47) == [] && reader.alarms.snoozed.map(\.title) == at(47) && reader.alarms.plan == reader.alarms.snoozed)
        reader.now += 360
        let due = reader.alarms.takeDue(now: reader.now)
        #expect(due.map(\.title) == at(47) && due.map(\.level) == [40])
        #expect(due.first?.body.hasSuffix("in 2h 34m.") == true)
    }

    @Test func nothingRingsAfterTheReset() {
        // One rings, and one is snoozed, when the period ends.
        var reader = Reader([40], weekly: [30])
        _ = reader.read(10, weekly: 10)
        _ = reader.read(40, weekly: 30)
        let reset = reader.reset!
        reader.alarms.snooze(reader.alarms.ringing[0], until: reset - 60, now: reader.now)
        #expect(reader.alarms.snoozed.count == 1)
        #expect(reader.alarms.takeDue(now: reset + 1).isEmpty && reader.alarms.snoozed.isEmpty)
        #expect(reader.alarms.ringing.map(\.title) == ["Work: Weekly limit at 30%"])
        // A snooze that would end after the reset does not ring again.
        reader.nextPeriod()
        _ = reader.read(50)
        let alarm = reader.alarms.ringing.last!
        reader.alarms.snooze(alarm, until: reader.reset! + 60, now: reader.now)
        #expect(reader.alarms.snoozed.isEmpty && reader.alarms.ringing.count == 1)
    }

    @Test func aNewPeriodEndsTheOldAlarm() {
        // The provider can also reset the limit early.
        var reader = Reader([40])
        _ = reader.read(40)
        reader.reset! += 3 * 3600
        #expect(reader.read(3) == [] && reader.alarms.ringing.isEmpty)
        #expect(reader.read(40) == at(40))
    }

    @Test func aNumberThatGoesDownAndUpDoesNotRingTwice() {
        var reader = Reader([40])
        #expect(reader.read(42) == at(42) && reader.read(31) == [] && reader.read(43) == [])
    }

    @Test func aResetTimeThatShiftsIsTheSamePeriod() {
        var reader = Reader([40])
        _ = reader.read(42)
        for shift in [5.0, -9, 40, -40, 120] {
            reader.reset! += shift
            #expect(reader.read(42) == [])
        }
        // A report of an earlier period, for example from another login, does not start a new one again and again.
        let reset = reader.reset
        for _ in 0..<3 {
            reader.reset = reset! - 3600
            #expect(reader.read(41) == [])
            reader.reset = reset
            #expect(reader.read(42) == [])
        }
    }

    @Test func aPeriodCanStartWithoutAResetTime() {
        var reader = Reader([40])
        _ = reader.read(42)
        // The period has ended, and the next one starts with the next message.
        reader.now = reader.reset! + 60
        reader.reset = nil
        #expect(reader.read(0) == [] && reader.read(0) == [])
        reader.reset = reader.now + 5 * 3600
        #expect(reader.read(41) == at(41))
        // The time can be missing for a moment in the middle of a period.
        let reset = reader.reset
        reader.reset = nil
        #expect(reader.read(0) == [])
        reader.reset = reset
        #expect(reader.read(43) == [])
    }

    @Test func aNewLevelBelowTheUsageWaitsForTheNextPeriod() {
        var reader = Reader([], used: 50)
        #expect(reader.watch.reached(reader.account, .fiveHour, now: reader.now) == 50)
        reader.set([40, 50, 60])
        #expect(reader.read(50) == [] && reader.read(55) == [] && reader.read(60) == at(60))
        reader.set([40, 50, 60, 58])
        #expect(reader.read(62) == [])
        reader.nextPeriod()
        #expect(reader.watch.reached(reader.account, .fiveHour, now: reader.now) == 0)
        #expect(reader.read(41) == at(41) && reader.read(51) == at(51))
    }

    @Test func aRemovedLevelThatComesBackDoesNotRingTwice() {
        var reader = Reader([40])
        _ = reader.read(42)
        reader.set([])
        #expect(reader.alarms.ringing.isEmpty)
        reader.set([40])
        #expect(reader.read(43) == [])
    }

    @Test func aLevelReachedWhileClosedRingsInTheSamePeriod() throws {
        var reader = Reader([40, 60], used: 30)
        reader.now += 3600
        try reader.restart()
        #expect(reader.read(47) == at(47))
        // Not again after the next restart, but the alarm that nobody answered keeps ringing, with the time that is left now.
        try reader.restart()
        #expect(reader.read(48) == [])
        reader.now += 600
        let due = reader.alarms.takeDue(now: reader.now)
        #expect(due.map(\.title) == at(47) && due.first?.body.hasSuffix("in 1h 35m.") == true)
        // Closed over the reset: the first number of the new period counts from 0.
        reader.nextPeriod()
        try reader.restart()
        #expect(reader.read(41) == at(41))
    }

    @Test func theFirstNumbersOfAnAccountRingNothing() throws {
        // Nobody knows when the usage passed the level.
        var reader = Reader([40, 60], used: nil)
        #expect(reader.read(50) == [] && reader.read(61) == at(61))
        // The same after an update from a version without usage alarms, which only saved the numbers.
        var updated = Reader([], used: 50)
        updated.watch = UsageWatch()
        updated.watch.begin(with: updated.usage)
        updated.set([40, 60])
        #expect(updated.read(51) == [] && updated.read(60) == at(60))
    }

    @Test func oldNumbersRingNothing() {
        var reader = Reader([40, 60], used: 30)
        #expect(reader.read(45, age: 1801) == [])
        #expect(reader.read(45, age: 1799) == at(45))
        // A new level that is below an old number on the screen waits too.
        var added = Reader([60], used: 30)
        _ = added.read(45, age: 1801)
        added.set([43, 60])
        #expect(added.read(46) == [] && added.read(60) == at(60))
        // A period that has already ended.
        var ended = Reader([40], used: 30)
        ended.now = ended.reset! + 10
        #expect(ended.read(99) == [])
    }

    @Test func aReportWithOneLimitSaysNothingAboutTheOther() {
        var reader = Reader([40], weekly: [40])
        _ = reader.read(10, weekly: 10)
        let shown = UsageSnapshot(capturedAt: reader.now, fiveHour: UsageWindow(usedPercentage: 45, resetsAt: reader.reset),
                                  weekly: UsageWindow(usedPercentage: 45, resetsAt: date(2026, 12, 31, 9, 0)))
        var report = shown
        report.weekly = nil
        #expect(reader.read(report, shown: shown) == at(45))
    }

    @Test func usageWithoutAResetTimeIsNotLost() {
        // The reset becomes known later: the alarm that rings, and the one that is snoozed, end with it.
        for isSnoozed in [false, true] {
            var reader = Reader([40])
            let reset = reader.reset!
            reader.reset = nil
            reader.watch = UsageWatch()
            _ = reader.read(0)
            #expect(reader.read(45) == at(45) && reader.alarms.ringing[0].expires == nil)
            if isSnoozed { reader.alarms.snooze(reader.alarms.ringing[0], until: reader.now + 60, now: reader.now) }
            reader.reset = reset
            #expect(reader.read(46) == [])
            let alarm = isSnoozed ? reader.alarms.snoozed.first : reader.alarms.ringing.first
            #expect(alarm?.expires == reset && alarm?.level == 40)
            if !isSnoozed { #expect(alarm?.title == at(45)[0] && alarm?.body.hasSuffix("in 2h 45m.") == true) }
            #expect(reader.alarms.takeDue(now: reset).isEmpty && reader.alarms.ringing.isEmpty && reader.alarms.snoozed.isEmpty)
        }
        // The next period has started in between, because the number is lower.
        var reader = Reader([40])
        let reset = reader.reset!
        reader.reset = nil
        reader.watch = UsageWatch()
        _ = reader.read(0)
        #expect(reader.read(45) == at(45))
        reader.reset = reset + 5 * 3600
        #expect(reader.read(12) == [] && reader.alarms.ringing.isEmpty)
        #expect(reader.read(41) == at(41))
    }

    /// The first number has no reset time and rings. `after` minutes later there is a time, and the period of it has begun `start` minutes after the first number.
    private func withoutTime(_ first: Double, kind: LimitKind = .fiveHour, after: Double = 5, start: Double, then numbers: Double...) -> [[String]] {
        var reader = Reader(kind == .fiveHour ? [40] : [], weekly: kind == .weekly ? [40] : [], used: nil)
        func read(_ used: Double, _ reset: Date?) -> [String] {
            var report = UsageSnapshot(capturedAt: reader.now)
            report[kind] = UsageWindow(usedPercentage: used, resetsAt: reset)
            return reader.read(report, shown: report)
        }
        #expect(read(0, nil) == [])
        #expect(read(first, nil).count == 1)
        let reset = reader.now + start * 60 + (kind == .fiveHour ? 5 * 3600 : 7 * 86400)
        reader.now += after * 60
        return numbers.map { read($0, reset) }
    }

    @Test func aSmallDropIsNotANewPeriod() {
        // The provider corrects the number, or only the rounding changes. The reset time can shift, so the start is not exact.
        for start in [-240.0, -5, 0, 1, 4] {
            #expect(withoutTime(45, start: start, then: 44) == [[]])
            #expect(withoutTime(45.5, start: start, then: 45.4, 46) == [[], []])
            #expect(withoutTime(45, start: start, then: 41, 39, 41, 45) == [[], [], [], []])
        }
        // The week has another length. The 5-hour limit would have started again long ago.
        #expect(withoutTime(45, kind: .weekly, after: 3 * 1440, start: -1440, then: 44, 46) == [[], []])
    }

    @Test func aNewPeriodIsFoundByItsStart() {
        // The number of the new period can be lower, the same, or higher.
        #expect(withoutTime(45, after: 60, start: 30, then: 12, 41) == [[], at(41)])
        #expect(withoutTime(45, after: 60, start: 30, then: 45) == [at(45)] && withoutTime(45, after: 60, start: 30, then: 50, 51) == [at(50), []])
        #expect(withoutTime(45, kind: .weekly, after: 3 * 1440, start: 1440, then: 50) == [["Work: Weekly limit at 50%"]])
        // The last number without a time is from the new period, but the usage has not grown since the old one.
        var reader = Reader([40], used: nil)
        let reset = reader.now + 6 * 3600
        reader.reset = nil
        #expect(reader.read(0) == [] && reader.read(45) == at(45))
        reader.now += 2 * 3600
        #expect(reader.read(30) == [])
        reader.reset = reset
        #expect(reader.read(41) == at(41))
    }

    @Test func aNumberWithoutATimeJustBeforeTheReset() {
        // The period ends as usual one minute later. The next one is new, although the start is so near.
        var reader = Reader([40])
        let old = reader.reset!
        #expect(reader.read(42) == at(42))
        reader.now = old - 60
        reader.reset = nil
        #expect(reader.read(50) == [])
        reader.now = old + 120
        reader.reset = old + 5 * 3600 + 5
        #expect(reader.read(1) == [] && reader.read(41) == at(41))
    }

    @Test func theTimeOfTheMeasurementCounts() {
        // Measured 25 minutes before it is read. The new period has started in between.
        var reader = Reader([40], used: nil)
        reader.reset = nil
        #expect(reader.read(0) == [] && reader.read(45, age: 1500) == at(45))
        reader.reset = reader.now - 600 + 5 * 3600
        #expect(reader.read(50) == at(50))
        // The same with numbers that were saved before there were usage alarms.
        for (start, rings) in [(-5400.0, false), (-1200, true)] {
            var saved = Reader([40], used: nil)
            var report = UsageSnapshot(capturedAt: saved.now - 3600)
            report[.fiveHour] = UsageWindow(usedPercentage: 45, resetsAt: nil)
            saved.watch = UsageWatch()
            saved.watch.begin(with: [saved.account.id: report])
            saved.reset = saved.now + start + 5 * 3600
            #expect(saved.read(44) == (rings ? at(44) : []))
        }
    }

    @Test func anOldNumberWithoutATimeStaysInItsPeriod() {
        // It is still on the screen seven hours later. A new level changes nothing for the others.
        var reader = Reader([27, 66], used: nil)
        reader.reset = nil
        #expect(reader.read(0) == [] && reader.read(77) == at(77))
        reader.now += 7 * 3600
        reader.set([27, 66, 68])
        #expect(reader.watch.spent(reader.account, .fiveHour, now: reader.now) == [27, 66, 68])
        // Measured shortly before the reset, and read shortly after it.
        var late = Reader([40])
        #expect(late.read(45) == at(45))
        late.now = late.reset! + 300
        late.reset = nil
        #expect(late.read(46, age: 600) == [])
        #expect(late.read(41, age: 60) == at(41))
    }

    @Test func aNewPeriodThatRingsBeforeItsTimeIsKnown() {
        // The provider resets the limit early, and for a moment it does not tell the new time.
        var reader = Reader([40, 60])
        #expect(reader.read(42) == at(42))
        reader.now += 3600
        let new = reader.now - 1800 + 5 * 3600
        reader.reset = nil
        #expect(reader.read(65) == at(65))
        reader.now += 300
        reader.reset = new
        #expect(reader.read(66) == [])
        // It ends with the new period, not with the old one.
        #expect(reader.alarms.ringing.map(\.expires) == [new] && reader.alarms.ringing[0].body == UsageAlarm.body(reset: new, now: reader.now))
        reader.nextPeriod()
        reader.reset = new + 5 * 3600
        #expect(reader.read(45) == at(45))
    }

    @Test func progressSavedByAnOlderVersionLoads() throws {
        var reader = Reader([40, 60], used: nil)
        let id = UsageAlarm.id(reader.account.id, .fiveHour)
        reader.watch = try JSONDecoder().decode(UsageWatch.self, from: Data(#"{"progress":{"\#(id)":{"reached":45}}}"#.utf8))
        // Nobody knows when it was read. So it counts for this period, and nothing rings twice.
        #expect(reader.read(44) == [] && reader.read(61) == at(61))
        reader.watch = try JSONDecoder().decode(UsageWatch.self, from: Data(#"{"progress":{"\#(id)":{"reached":45,"reset":\#(reader.reset!.timeIntervalSinceReferenceDate)}}}"#.utf8))
        #expect(reader.read(46) == [])
        reader.nextPeriod()
        #expect(reader.read(41) == at(41))
    }

    @Test func aNewLevelStillWaitsWhenTheOlderOneGoes() throws {
        // The panel shows 45% from an old report, and the alarm for 40% waits for fresh numbers.
        func reader(_ levels: [Int]) -> Reader {
            var reader = Reader(levels, used: 30)
            #expect(reader.read(45, age: 1801) == [])
            return reader
        }
        for restarts in [false, true] {
            var added = reader([40])
            added.set([40, 43])
            if restarts { try added.restart() }
            added.set([43])
            if restarts { try added.restart() }
            #expect(added.read(46) == [])
            added.nextPeriod()
            #expect(added.read(43) == at(43))
        }
        // This one is as old as the one that goes.
        var old = reader([40, 43])
        old.set([43])
        #expect(old.read(46) == at(46))
        // It goes too, and comes back when the panel shows a new, lower number.
        var again = reader([40])
        again.set([40, 43])
        again.set([40])
        #expect(again.read(35) == [])
        again.set([40, 43])
        again.set([43])
        #expect(again.read(46) == at(46))
    }

    @Test func aNewLevelDoesNotSilenceAnOlderOne() {
        // The panel shows 45% from an old report, and the alarm for 35% waits for fresh numbers.
        func reader() -> Reader {
            var reader = Reader([35, 60], used: 30)
            #expect(reader.read(45, age: 1801) == [])
            return reader
        }
        var added = reader()
        added.set([35, 40, 60])
        #expect(added.read(46) == at(46) && added.read(47) == [])
        // A new level below it, or in the place of it, is not older.
        for levels in [[33, 35, 60], [40, 60], [33, 60]] {
            var changed = reader()
            changed.set(levels)
            #expect(changed.read(46) == (levels.contains(35) ? at(46) : []))
        }
        // In a new period too.
        var next = Reader([35, 60], used: 50)
        next.nextPeriod()
        #expect(next.read(45, age: 1801) == [])
        next.set([35, 40, 60])
        #expect(next.read(46) == at(46))
    }

    @Test func thePercentageIsNeverCutOff() {
        func title(_ name: String, _ length: Int, _ usage: String = "5-hour limit at 100%") -> String {
            PlannedAlarm(id: "usage.x", title: "\(name): \(usage)", body: "", fireDate: .now, level: 100).title(upTo: length)
        }
        #expect(title("Work", 30) == "Work: 5-hour limit at 100%")
        #expect(title("Side project", 30) == "Side pr…: 5-hour limit at 100%")
        #expect(title("Side project", 30, "Weekly limit at 4%") == "Side proj…: Weekly limit at 4%")
        #expect(title("Side project", 5).hasSuffix("5-hour limit at 100%"))
        #expect(title("Team: long name of a project", 30) == "Team: l…: 5-hour limit at 100%")
        // Other alarms are cut off at the end, as before.
        let own = PlannedAlarm(id: "custom.x", title: "Call: the office about the new room", body: "", fireDate: .now)
        #expect(own.usageParts == nil && own.title(upTo: 30) == "Call: the office about the ne…")
        // The menu bar.
        var reader = Reader([40])
        reader.preferences.accounts[0].name = "Side project"
        _ = reader.read(41)
        #expect(reader.alarms.menuBarTitle == "Side pro…: 5-hour limit at 41%")
        reader.alarms.ring(own)
        #expect(reader.alarms.menuBarTitle?.hasSuffix("5-hour limit at 41% +1") == true)
        reader.alarms.stop(reader.alarms.ringing[0], now: reader.now)
        #expect(reader.alarms.menuBarTitle == "Call: the office about the ne…")
        #expect(ActiveAlarms().menuBarTitle == nil)
    }

    @Test func timesSetByHandChangeNothing() {
        var reader = Reader([40])
        (reader.preferences.accounts[0].manual.fiveHourEnabled, reader.preferences.accounts[0].manual.fiveHourReset) = (true, reader.now + 60)
        #expect(reader.read(41) == at(41) && reader.alarms.ringing[0].expires == reader.reset)
        reader.now += 120
        #expect(reader.read(42) == [] && reader.alarms.takeDue(now: reader.now).isEmpty && reader.alarms.ringing.count == 1)
    }

    @Test func whatTheUserRemovesStopsRinging() {
        let changes: [(inout Preferences) -> Void] = [
            { $0.accounts[0][levels: .fiveHour] = UsageLevels([35, 80]) }, { $0.accounts[0].limits = .noLimits },
            { $0.accounts[0].limits = .weeklyOnly }, { $0.accounts[0].isAutomatic = false }, { $0.accounts.removeAll() },
        ]
        for change in changes {
            var reader = Reader([40, 80])
            _ = reader.read(41)
            let alarm = reader.alarms.ringing[0]
            #expect(reader.preferences.wants(alarm) && reader.preferences.wants(alarm.snoozed(until: reader.now)))
            change(&reader.preferences)
            #expect(!reader.preferences.wants(alarm) && !reader.preferences.wants(alarm.snoozed(until: reader.now)))
        }
        // Another level can go, and other alarms are not concerned.
        var reader = Reader([35, 40])
        _ = reader.read(41)
        reader.set([40])
        #expect(reader.alarms.ringing.count == 1)
        #expect(Preferences().wants(PlannedAlarm(id: "custom.x", title: "", body: "", fireDate: reader.now)))
    }

    @Test func limitBellAsksMoreOftenWhileALevelCanRing() {
        func interval(_ reader: Reader) -> TimeInterval { reader.watch.interval(for: reader.account, reported: reader.usage[reader.account.id], in: reader.preferences, now: reader.now) }
        #expect(interval(Reader([])) == 600 && interval(Reader([40])) == 300)
        var reader = Reader([40, 60])
        _ = reader.read(45)
        #expect(interval(reader) == 300)
        _ = reader.read(60)
        #expect(interval(reader) == 600)
        reader.nextPeriod()
        #expect(interval(reader) == 300)
        reader.preferences.accounts[0].limits = .noLimits
        #expect(interval(reader) == 600)
        // The plan does not report this limit.
        #expect(interval(Reader([], weekly: [50])) == 600)
    }

    @Test func aNotificationKeepsWhatSnoozeNeeds() throws {
        var reader = Reader([40])
        _ = reader.read(41)
        let alarm = reader.alarms.ringing[0]
        func delivered(_ alarm: PlannedAlarm) throws -> PlannedAlarm {
            // macOS saves it as a property list.
            let data = try PropertyListSerialization.data(fromPropertyList: alarm.userInfo, format: .binary, options: 0)
            let info = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            return PlannedAlarm(id: alarm.id, title: alarm.title, body: alarm.body, fireDate: alarm.fireDate, userInfo: info)
        }
        #expect(try delivered(alarm) == alarm)
        let own = PlannedAlarm(id: "reset.x", title: "Resets in 10m", body: "", fireDate: reader.now, titleAfterSnooze: "Limit")
        #expect(try delivered(own) == own && own.userInfo.count == 1)
    }

    @Test func aForgottenAccountStartsAgain() {
        var reader = Reader([40])
        _ = reader.read(41)
        reader.watch.forget(reader.account.id)
        #expect(reader.watch == UsageWatch())
    }
}
