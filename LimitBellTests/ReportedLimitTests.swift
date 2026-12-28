import Foundation
import Testing

/// Which reset counts for a limit: the one that the provider reports, or the one that the user has set by hand with "Adjust".
@MainActor struct ReportedLimitTests {
    private let now = date(2026, 12, 28, 15, 0)
    private let reset = date(2026, 12, 28, 17, 45)
    private let byHand = date(2026, 12, 28, 16, 20)

    private func account(_ provider: Provider = .claude) -> Account {
        var account = Account(provider: provider, isAutomatic: provider.source != nil)
        account.manual = ManualTimes(fiveHourEnabled: true, fiveHourReset: byHand, weeklyEnabled: true, weekday: 5, hour: 9)
        account.fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 0)
        return account
    }

    private func numbers(_ used: Double = 24, reset: Date?, weekly: Bool = true, fiveHour: Bool = true) -> UsageSnapshot {
        UsageSnapshot(capturedAt: now, fiveHour: fiveHour ? UsageWindow(usedPercentage: used, resetsAt: reset) : nil,
                      weekly: weekly ? UsageWindow(usedPercentage: 41, resetsAt: date(2026, 12, 30, 12, 0)) : nil)
    }

    private func state(_ account: Account, _ usage: UsageSnapshot?, _ kind: LimitKind = .fiveHour, known: Set<LimitKind> = [], now: Date? = nil) -> LimitState {
        account.state(kind, reported: usage, known: known, now: now ?? self.now, calendar: stockholm)
    }

    /// The plan, as the app makes it.
    private func plan(_ account: Account, _ usage: UsageSnapshot?, now: Date? = nil) -> [PlannedAlarm] {
        AlarmPlanner.plan(accounts: [account], reset: { state($0, usage, $1, now: now).reset }, isManual: { state($0, usage, $1, now: now).isManual },
                          custom: [], now: now ?? self.now, calendar: stockholm)
    }

    @Test func realNumbersReplaceTimesSetByHand() {
        let account = account(), usage = numbers(reset: reset)
        for kind in LimitKind.allCases { #expect(account.isReported(kind, in: usage)) }
        #expect(state(account, usage) == LimitState(usedPercentage: 24, reset: reset, isManual: false, hasPassed: false))
        #expect(state(account, usage, .weekly).reset == date(2026, 12, 30, 12, 0))
        #expect(account.kinds(reported: usage) == [.fiveHour, .weekly])
        #expect(plan(account, usage).map(\.fireDate) == [reset])
        // Long after the time set by hand, the alarm rings for later periods too.
        let later = numbers(reset: reset + 5 * 3600)
        #expect(plan(account, later, now: reset + 60).map(\.fireDate) == [reset + 5 * 3600])
    }

    @Test func withoutNumbersTheTimeSetByHandCounts() {
        var off = account()
        off.isAutomatic = false
        // Never any numbers, a provider without a source, and an account whose automatic reading is off.
        for (account, usage) in [(account(), nil), (account(.gemini), nil), (off, numbers(reset: reset))] as [(Account, UsageSnapshot?)] {
            for kind in LimitKind.allCases { #expect(!account.isReported(kind, in: usage, known: [.fiveHour, .weekly])) }
            #expect(state(account, usage) == LimitState(usedPercentage: nil, reset: byHand, isManual: true, hasPassed: false))
            #expect(state(account, usage, .weekly).reset == date(2026, 12, 31, 9, 0))
            #expect(plan(account, usage).map(\.fireDate) == [byHand])
            #expect(plan(account, usage)[0].isManual == true)
        }
        var empty = account(.gemini)
        empty.manual = ManualTimes()
        #expect(state(empty, nil) == LimitState(usedPercentage: nil, reset: nil, isManual: false, hasPassed: false))
        #expect(empty.kinds(reported: nil) == [.fiveHour, .weekly])
    }

    @Test func eachLimitDecidesForItself() {
        // The plan has only a weekly limit. The 5-hour time that the user has set stays as it is.
        let account = account(), usage = numbers(reset: nil, fiveHour: false)
        #expect(!account.isReported(.fiveHour, in: usage) && account.isReported(.weekly, in: usage))
        #expect(account.kinds(reported: usage) == [.fiveHour, .weekly])
        #expect(state(account, usage).reset == byHand && !state(account, usage, .weekly).isManual)
        // No limits at all.
        #expect(account.kinds(reported: UsageSnapshot(capturedAt: now)) == [.fiveHour, .weekly])
        var none = account
        none.manual = ManualTimes()
        #expect(none.kinds(reported: UsageSnapshot(capturedAt: now)) == [] && none.kinds(reported: usage) == [.weekly])
    }

    @Test func aKnownLimitStaysKnown() throws {
        let account = account()
        var watch = UsageWatch(), preferences = Preferences()
        preferences.accounts = [account]
        #expect(watch.known(account.id) == [])
        _ = watch.read(numbers(reset: reset), shown: numbers(reset: reset), of: account, in: preferences, now: now)
        // No period runs, the reset has passed for a minute or for two months, and one report lacks this limit.
        let others: [(UsageSnapshot, TimeInterval)] = [(numbers(0, reset: nil), 0), (numbers(reset: reset), reset.timeIntervalSince(now) + 60),
                                                      (numbers(reset: reset), 60 * 86400), (numbers(reset: nil, fiveHour: false), 0)]
        for (usage, wait) in others {
            let known = watch.known(account.id), later = now + wait
            #expect(known == [.fiveHour, .weekly])
            #expect(account.isReported(.fiveHour, in: usage, known: known))
            let state = state(account, usage, known: known, now: later)
            #expect(!state.isManual && state.reset == usage.fiveHour?.resetsAt)
            #expect(state.hasPassed == (wait > 0))
            // Without numbers, the limit is not on the card, as for every plan without it.
            #expect(account.kinds(reported: usage, known: known) == (usage.fiveHour == nil ? [.weekly] : [.fiveHour, .weekly]))
        }
        // After a restart, and after an update from a version that has saved only the numbers.
        #expect(try JSONDecoder().decode(UsageWatch.self, from: JSONEncoder().encode(watch)).known(account.id) == [.fiveHour, .weekly])
        var updated = UsageWatch()
        updated.begin(with: [account.id: numbers(reset: reset, weekly: false)])
        #expect(updated.known(account.id) == [.fiveHour] && updated.known(UUID()) == [])
        // "Clear saved usage", or another folder: LimitBell knows nothing about the new login.
        watch.forget(account.id)
        #expect(watch.known(account.id) == [] && state(account, nil, known: watch.known(account.id)).reset == byHand)
    }

    @Test func theAlarmMovesToTheReportedReset() {
        let account = account(), usage = numbers(reset: reset)
        var alarms = ActiveAlarms()
        alarms.replan(plan(account, nil))
        #expect(alarms.plan.map(\.fireDate) == [byHand])
        // The numbers arrive before the time set by hand.
        alarms.replan(plan(account, usage))
        #expect(alarms.takeDue(now: byHand + 1).isEmpty)
        #expect(alarms.takeDue(now: reset + 1).map(\.fireDate) == [reset])
        alarms.replan(plan(account, usage, now: reset + 1))
        #expect(alarms.plan.isEmpty)
        // No period runs: nothing rings, and not the old time either.
        alarms.replan(plan(account, nil))
        alarms.replan(plan(account, numbers(0, reset: nil)))
        #expect(alarms.plan.isEmpty)
    }

    @Test func theSameResetDoesNotRingAgain() {
        let account = account(), after = byHand + 1
        /// The time set by hand has rung. Then the first numbers arrive.
        func rung() -> ActiveAlarms {
            var alarms = ActiveAlarms()
            alarms.replan(plan(account, nil))
            alarms.takeDue(now: after).forEach { alarms.ring($0) }
            #expect(alarms.ringing.count == 1)
            return alarms
        }
        for (minutes, rings) in [(1, false), (4, false), (5, false), (6, true), (90, true), (300, true)] {
            var alarms = rung()
            let reported = byHand + Double(minutes * 60)
            alarms.replan(plan(account, numbers(reset: reported), now: after))
            #expect(alarms.plan.map(\.fireDate) == (rings ? [reported] : []), "\(minutes) min")
            // It still rings from before, and there is one banner and one answer for it.
            alarms.takeDue(now: reported + 1).forEach { alarms.ring($0) }
            #expect(alarms.ringing.map(\.fireDate) == [rings ? reported : byHand])
            alarms.stop(alarms.ringing[0], now: reported + 1)
            #expect(alarms.ringing.isEmpty)
        }
        // The user corrects the time by four minutes. This is a new time, and it rings.
        var corrected = account
        corrected.manual.fiveHourReset = byHand + 240
        var alarms = rung()
        alarms.replan(plan(corrected, nil, now: after))
        #expect(alarms.plan.map(\.fireDate) == [byHand + 240])
    }

    @Test func olderSettingsLoad() throws {
        // As the version before saved them, with both times set by hand.
        let old = #"{"accounts":[{"fiveHourAlarm":{"isEnabled":true,"minutesBefore":0},"id":"00000000-0000-0000-0000-000000000001","isAutomatic":true,"manual":{"fiveHourEnabled":true,"fiveHourReset":820167600,"hour":8,"minute":30,"weekday":5,"weeklyEnabled":true},"name":"","provider":"claude","showsInMenuBar":true,"weeklyAlarm":{"isEnabled":false,"minutesBefore":0}}],"customAlarms":[],"menuBarStyle":"percent","ringUntilStopped":false,"snoozeMinutes":10,"soundName":"Glass"}"#
        let preferences = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        let account = preferences.accounts[0]
        #expect(state(account, numbers(reset: reset)).reset == reset)
        // The values stay, and count again without numbers.
        let saved = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        #expect(saved == preferences && saved.accounts[0].manual.fiveHourEnabled && saved.accounts[0].manual.weekday == 5)
        #expect(state(account, nil).reset == Date(timeIntervalSinceReferenceDate: 820167600) && state(account, nil).isManual)
        // An alarm that was ringing at the time of the update.
        let ringing = try JSONDecoder().decode([PlannedAlarm].self, from: Data(#"[{"id":"reset.x.fiveHour","title":"T","body":"B","fireDate":820167600}]"#.utf8))
        #expect(ringing[0].isManual == nil)
        // What the new version saves for a reported reset is the same as before.
        #expect(!String(decoding: try JSONEncoder().encode(plan(account, numbers(reset: reset))), as: UTF8.self).contains("isManual"))
    }
}
