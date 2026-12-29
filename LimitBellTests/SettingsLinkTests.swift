import Foundation
import Testing

/// The settings window is a program of its own. These are its messages, and the moments at which LimitBell looks at the time.
@MainActor struct SettingsLinkTests {
    private let zero = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theWindowGetsTheWholeState() throws {
        var state = SettingsState(dataDirectory: URL(filePath: "/tmp/data"))
        let account = Account(provider: .claude), hooks = TaskHooks(tool: .codex, loginFolder: URL(filePath: "/tmp/codex"), dataDirectory: URL(filePath: "/tmp/data"))
        state.preferences.accounts = [account]
        state.preferences.customAlarms = [CustomAlarm(label: "Report", date: zero)]
        (state.selectedAccount, state.withUsage) = (account.id, [account.id])
        (state.problems, state.bridgeStatus, state.taskStatus) = ([account.id: "No answer\nat all"], [account.id: .connected], [hooks: .connected])
        (state.taskProblem, state.answered, state.openings) = (TaskProblem(hooks: hooks, text: "Problem"), 3, 2)
        let line = try JSONEncoder().encode(state)
        // Each message is one line.
        #expect(!line.contains(0x0A))
        #expect(try JSONDecoder().decode(SettingsState.self, from: line) == state)
    }

    @Test func messagesArriveWholeAndInOrder() async throws {
        let pipe = Pipe(), other = Pipe()
        var texts: [String] = []
        let messages = AsyncStream<String?> { stream in
            let line = MessageLine(input: pipe.fileHandleForReading, output: other.fileHandleForWriting) { data in
                stream.yield(try? JSONDecoder().decode([String].self, from: data).first)
            } onEnd: { stream.finish() }
            stream.onTermination = { _ in line.close() }
        }
        let long = String(repeating: "é\n", count: 100_000)
        let writer = Task.detached {
            for text in ["first", long, "last"] {
                var data = try JSONEncoder().encode([text]) + [0x0A]
                // In pieces, as a pipe can deliver them.
                while !data.isEmpty {
                    try pipe.fileHandleForWriting.write(contentsOf: data.prefix(30_000))
                    data = Data(data.dropFirst(30_000))
                }
            }
            try pipe.fileHandleForWriting.close()
        }
        for await text in messages { texts.append(text ?? "unreadable") }
        try await writer.value
        #expect(texts == ["first", long, "last"])
    }

    @Test func settingsNeverTouchAlarms() {
        var saved = Preferences(), a = Account(provider: .claude), b = Account(provider: .codex)
        (a.name, b.name) = ("A", "B")
        saved.accounts = [a, b]
        var new = saved
        // In the meantime, the user has changed alarms in the panel and added an account.
        let c = Account(provider: .gemini)
        saved.accounts[0].fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 15)
        saved.accounts.append(c)
        saved.customAlarms = [CustomAlarm(label: "New", date: zero)]
        // In the window: another name, order and sound.
        (new.accounts[0].name, new.accounts[1].showsInMenuBar) = ("Work", !b.showsInMenuBar)
        new.accounts.swapAt(0, 1)
        new.snoozeMinutes = 25
        saved.takeSettings(from: new)
        #expect(saved.accounts.map(\.id) == [b.id, a.id, c.id])
        #expect(saved.accounts[1].name == "Work" && saved.accounts[0].showsInMenuBar != b.showsInMenuBar)
        #expect(saved.accounts[1].fiveHourAlarm == ResetAlarm(isEnabled: true, minutesBefore: 15))
        #expect(saved.customAlarms.map(\.label) == ["New"] && saved.snoozeMinutes == 25)
    }

    @Test func theNextReadingIsKnown() {
        for failures in 0...5 {
            var schedule = ToolSchedule(), now = zero
            for i in 0...failures {
                schedule.begin(now)
                // The answer comes first.
                #expect(schedule.next == nil)
                let counts = schedule.end(now, now: now + 2, failed: i < failures)
                #expect(counts)
                let next = schedule.next!
                #expect(!schedule.isDue(next - 1) && schedule.isDue(next))
                now = next
            }
        }
    }

    /// LimitBell looks only when a file comes, and at the moments that `nextCheck` gives. That must find everything as soon as a look every half second.
    @Test func noChangeOfTheTasksIsMissed() {
        typealias Event = TaskSession.Event
        func event(_ time: Double, _ name: String, _ tasks: [TaskSession.Task] = []) -> Event { Event(date: zero + time, name: name, process: 1, folder: "a", tasks: tasks) }
        let agent = TaskSession.Task(type: "subagent", status: "running"), command = TaskSession.Task(type: "shell", status: "running")
        let claude: [(Double, TaskSession.Kind, Event)] = [
            (1, .start, event(1, "Start")), (40, .wait, event(40, "Ask")), (47, .stop, event(47, "Stop", [agent])), (300, .start, event(300, "Start")),
            (303, .stop, event(303, "Stop")), (306, .start, event(306, "Start")), (420, .stop, event(420, "Stop", [command])), (900, .start, event(900, "Start")), (901, .stop, event(901, "Stop")),
        ]
        let codex: [(Double, TaskSession.Kind, Event)] = [(2, .start, event(2, "Start")), (3, .model, event(3, "")), (30, .stop, event(30, "Stop")), (700, .start, event(700, "Start")), (710, .model, event(710, ""))]
        for (tool, events) in [(TaskTool.claude, claude), (.codex, codex)] {
            /// Each change, with its time.
            func changes(everyHalfSecond: Bool) -> [(what: String, time: Double)] {
                var watch = TaskWatch(now: zero), session = TaskSession(tool: tool, id: "a"), found: [(what: String, time: Double)] = [], last = "", time = 0.0
                while time < 50_000 {
                    for (at, kind, event) in events where at <= time { session.events[kind] = event }
                    let sessions = session.events.isEmpty ? [] : [session]
                    let report = watch.update(sessions, minutes: 0, now: zero + time) { _ in true }
                    let what = "\(report.working.count) \(report.waiting.count) \(report.hasCommand)"
                    if what != last { found.append((what, time)) }
                    last = what
                    if !report.finished.isEmpty { found.append(("finished \(report.finished.count)", time)) }
                    if let all = report.all { found.append(("all \(all.tasks.count)", time)) }
                    let file = events.map(\.0).first { $0 > time } ?? .infinity, moment = watch.nextCheck(sessions, after: zero + time).map { $0.timeIntervalSince(zero) } ?? .infinity
                    time = everyHalfSecond ? time + 0.5 : min(file, moment)
                }
                return found
            }
            let often = changes(everyHalfSecond: true), exact = changes(everyHalfSecond: false)
            #expect(often.map(\.what) == exact.map(\.what) && often.count > 6)
            for (a, b) in zip(often, exact) { #expect(b.time <= a.time + 0.02, "\(a) \(b)") }
        }
    }
}
