import Foundation
import Testing

@MainActor struct AccountTests {
    @Test func movesVersion1PreferencesIntoAnAccount() throws {
        let old = #"{"manual":{"fiveHourEnabled":false,"fiveHourReset":0,"weeklyEnabled":true,"weekday":5,"hour":8,"minute":30},"fiveHourAlarm":{"isEnabled":true,"minutesBefore":10},"weeklyAlarm":{"isEnabled":false,"minutesBefore":0},"customAlarms":[],"soundName":"Ping","ringUntilStopped":true,"menuBarStyle":"both"}"#
        let new = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(new.accounts.count == 1)
        #expect(new.accounts[0].provider == .claude)
        #expect(new.accounts[0].manual.weekday == 5)
        #expect(new.accounts[0].fiveHourAlarm == ResetAlarm(isEnabled: true, minutesBefore: 10))
        #expect(new.soundName == "Ping" && new.ringUntilStopped && new.menuBarStyle == .both)
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(new)) == new)
    }

    @Test func findsAccountsInTheSameFolder() {
        var p = Preferences()
        let work = Account(provider: .claude, name: "Work")
        p.accounts.append(work)
        #expect(p.accountSharingFolder(with: work)?.id == p.accounts[0].id)
        // The first account keeps the numbers.
        #expect(p.accountSharingFolder(with: p.accounts[0]) == nil)
        p.accounts[1].limits = .noLimits
        #expect(p.accountSharingFolder(with: p.accounts[1]) == nil)
        p.accounts[1].limits = nil
        p.accounts[1].folder = "~/.claude-work"
        #expect(p.accountSharingFolder(with: p.accounts[1]) == nil)
        p.accounts[1].folder = NSHomeDirectory() + "/.claude/"
        #expect(p.accountSharingFolder(with: p.accounts[1]) != nil)
    }

    @Test func showsOnlyTheLimitsOfThePlan() {
        let window = UsageWindow(usedPercentage: 1, resetsAt: .now)
        var a = Account(provider: .claude)
        #expect(a.kinds(reported: nil) == [.fiveHour, .weekly])
        #expect(a.kinds(reported: UsageSnapshot(capturedAt: .now, weekly: window)) == [.weekly])
        #expect(a.kinds(reported: UsageSnapshot(capturedAt: .now)) == [])
        a.limits = .weeklyOnly
        #expect(a.kinds(reported: UsageSnapshot(capturedAt: .now, fiveHour: window, weekly: window)) == [.weekly])
        a.limits = .noLimits
        #expect(a.kinds(reported: UsageSnapshot(capturedAt: .now, fiveHour: window, weekly: window)) == [])
        #expect(a.activeSource == nil)
    }

    @Test func readsAccountsSavedBeforePlanLimits() throws {
        let data = try JSONEncoder().encode(Preferences())
        #expect(!String(decoding: data, as: UTF8.self).contains("\"limits\""))
        #expect(try JSONDecoder().decode(Preferences.self, from: data).accounts[0].limits == nil)
    }

    /// One account from a newer version is enough to make all settings unreadable.
    @Test func keepsSettingsThatCannotBeRead() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "keep-\(UUID().uuidString)/LimitBell")
        let data = Data(DescriptionTests.old.replacingOccurrences(of: #""provider":"codex""#, with: #""provider":"new""#).utf8)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Preferences.self, from: data) }
        let now = date(2026, 12, 25, 14, 0)
        let first = try Preferences.keepUnreadable(data, in: folder, now: now)
        #expect(first.lastPathComponent.hasPrefix("unreadable-settings-2026122"))
        #expect(try Data(contentsOf: first) == data)
        // A second copy in the same second does not replace the first one.
        let second = try Preferences.keepUnreadable(Data("other".utf8), in: folder, now: now)
        #expect(second != first)
        #expect(try Data(contentsOf: first) == data)
        #expect(try Data(contentsOf: second) == Data("other".utf8))
    }

    @Test func reportsWhenNoCopyCanBeKept() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "file-\(UUID().uuidString)")
        try Data().write(to: file)
        #expect(throws: (any Error).self) { try Preferences.keepUnreadable(Data("x".utf8), in: file.appending(path: "folder")) }
    }

    @Test func recognisesTheFolderOfADesktopApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "folder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appending(path: "Local Storage"), withIntermediateDirectories: true)
        #expect(Account.folderProblem(folder) == nil)
        try FileManager.default.createDirectory(at: folder.appending(path: "GPUCache"), withIntermediateDirectories: true)
        #expect(Account.folderProblem(folder) != nil)
    }

    @Test func alarmsOfTwoAccountsStaySeparate() {
        let now = date(2026, 12, 25, 12, 0)
        let on = ResetAlarm(isEnabled: true, minutesBefore: 0)
        let accounts = [Account(provider: .claude, name: "Work", fiveHourAlarm: on), Account(provider: .codex, fiveHourAlarm: on)]
        let plan = AlarmPlanner.plan(accounts: accounts, reset: { a, _ in now + (a.provider == .codex ? 60 : 120) }, custom: [], now: now, calendar: stockholm)
        #expect(plan.map(\.title) == ["Codex: 5-hour limit reset", "Claude – Work: 5-hour limit reset"])
        #expect(Set(plan.map(\.id)).count == 2)
    }
}

@MainActor struct DurationTests {
    @Test func keepsDurationsInsideTheWindow() {
        #expect(DurationParts(minutes: 1590) == DurationParts(days: 1, hours: 2, minutes: 30))
        #expect(DurationParts(days: 1, hours: 2, minutes: 30).total(limitedTo: .weekly) == 1590)
        #expect(DurationParts(days: 9, hours: 5, minutes: 0).total(limitedTo: .weekly) == 7 * 1440)
        #expect(DurationParts(days: 0, hours: 5, minutes: 30).total(limitedTo: .fiveHour) == 300)
        #expect(DurationParts(days: 0, hours: -1, minutes: 75).total(limitedTo: .fiveHour) == 59)
        #expect(Format.duration(minutes: 1590) == "1d 2h 30m")
        #expect(Format.duration(minutes: 90) == "1h 30m")
    }

    @Test func stepsCarryOverAndStayInside() {
        #expect(DurationParts.stepped(59, by: 1, limitedTo: .fiveHour) == 60)
        #expect(DurationParts.stepped(60, by: -1, limitedTo: .fiveHour) == 59)
        #expect(DurationParts.stepped(30, by: -60, limitedTo: .fiveHour) == 30)
        #expect(DurationParts.stepped(270, by: 60, limitedTo: .fiveHour) == 300)
        #expect(DurationParts.stepped(7 * 1440, by: 1440, limitedTo: .weekly) == 7 * 1440)
    }

    @Test func customLeadTimeInDays() {
        let now = date(2026, 12, 25, 12, 0)
        let account = Account(provider: .claude, weeklyAlarm: ResetAlarm(isEnabled: true, minutesBefore: 1590))
        let plan = AlarmPlanner.plan(accounts: [account], reset: { _, _ in date(2026, 12, 29, 9, 0) }, custom: [], now: now, calendar: stockholm)
        #expect(plan.first?.fireDate == date(2026, 12, 28, 6, 30))
        #expect(plan.first?.title == "Claude: Weekly limit resets in 1d 2h 30m")
    }

    @Test func setsResetFromTimeLeft() {
        let now = date(2026, 12, 25, 12, 0)
        var manual = ManualTimes(fiveHourEnabled: true, weeklyEnabled: true)
        manual.setReset(.weekly, minutesFromNow: 3 * 1440 + 4 * 60 + 5, now: now, calendar: stockholm)
        manual.setReset(.fiveHour, minutesFromNow: 135, now: now, calendar: stockholm)
        #expect(manual.reset(.weekly, now: now, calendar: stockholm) == date(2026, 12, 28, 16, 5))
        #expect(manual.reset(.fiveHour, now: now, calendar: stockholm) == date(2026, 12, 25, 14, 15))
    }
}

@MainActor struct CodexTests {
    @Test func parsesBothWindows() throws {
        let line = #"{"id":2,"result":{"rateLimits":{"limitId":"other","primary":null},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":3,"windowDurationMins":300,"resetsAt":1000},"secondary":{"usedPercent":10,"windowDurationMins":10080,"resetsAt":2000},"planType":"team"}}}}"#
        let s = try CodexReader.parse(Data(line.utf8), now: .now)
        #expect(s.fiveHour == UsageWindow(usedPercentage: 3, resetsAt: Date(timeIntervalSince1970: 1000)))
        #expect(s.weekly?.usedPercentage == 10)
        #expect(s.plan == "team")
    }

    @Test func weeklyOnlyPlanIsNotShownAsFiveHours() throws {
        let line = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":40,"windowDurationMins":10080,"resetsAt":2000},"secondary":null}}}"#
        let s = try CodexReader.parse(Data(line.utf8), now: .now)
        #expect(s.fiveHour == nil && s.weekly?.usedPercentage == 40)
    }

    @Test func reportsErrors() {
        #expect(throws: ReadFailure(errorDescription: "Codex: sign in")) {
            try CodexReader.parse(Data(#"{"id":2,"error":{"code":-1,"message":"sign in"}}"#.utf8), now: .now)
        }
    }

    /// Talks to a stand-in script, never to the real Codex.
    func tool(_ body: String) throws -> (URL, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "codex")
        try Data(("#!/bin/sh\n" + body).utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return (url, dir)
    }

    @Test func readsThroughTheProtocol() async throws {
        let (url, home) = try tool(#"""
        read a; echo '{"method":"note"}'; echo '{"id":1,"result":{}}'; read b; read c
        case "$c" in *rateLimits/read*) echo "{\"id\":2,\"result\":{\"rateLimits\":{\"planType\":\"$(basename "$CODEX_HOME")\"}}}";; esac
        """#)
        #expect(try await CodexReader.read(tool: url, home: home, timeout: 10).plan == home.lastPathComponent)
    }

    @Test func survivesAToolThatStopsOrHangs() async throws {
        let (quits, home) = try tool("exit 1")
        await #expect(throws: ReadFailure.self) { try await CodexReader.read(tool: quits, home: home, timeout: 10) }
        let (hangs, home2) = try tool("exec sleep 20")
        await #expect(throws: ReadFailure.self) { try await CodexReader.read(tool: hangs, home: home2, timeout: 1) }
    }
}
