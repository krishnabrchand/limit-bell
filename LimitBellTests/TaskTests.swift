import Foundation
import Testing

@MainActor struct TaskTests {
    private typealias Event = TaskSession.Event
    private static let zero = Date(timeIntervalSince1970: 1_800_000_000)
    private static let agent = TaskSession.Task(type: "subagent", status: "running"), command = TaskSession.Task(type: "shell", status: "running")

    /// Writes events as the hook would, looks every 5 seconds, and shows the alarms and banners like the app.
    private struct World {
        var watch = TaskWatch(now: zero)
        var sessions: [TaskSession] = []
        var now = zero
        var dead: Set<Int32> = []
        var preferences = Preferences()
        var alarms = ActiveAlarms()
        var running = 0
        var waiting = 0
        var rang: [String] = []
        var banners: [String] = []
        private var banner: (tasks: [FinishedTask], date: Date) = ([], zero)
        private func process(_ id: String) -> Int32 { Int32(id.utf8.reduce(1) { $0 * 7 + Int($1) } % 100_000) }

        /// The project folder has the name of the session, without the part after a dot.
        mutating func add(_ id: String, _ kind: TaskSession.Kind, _ name: String = "Stop", _ tasks: [TaskSession.Task] = [], ago: Double = 0) {
            if !sessions.contains(where: { $0.id == id }) { sessions.append(TaskSession(id: id)) }
            let i = sessions.firstIndex { $0.id == id }!
            sessions[i].events[kind] = Event(date: now - ago, name: name, process: process(id), folder: String(id.prefix { $0 != "." }), tasks: tasks)
        }
        /// An event of Codex. An agent has the id of its session and its own, with "~" between them.
        mutating func codex(_ id: String, _ kind: TaskSession.Kind, _ name: String = "") {
            let session = String(id.prefix { $0 != "~" })
            if !sessions.contains(where: { $0.id == session }) { sessions.append(TaskSession(tool: .codex, id: session)) }
            let i = sessions.firstIndex { $0.id == session }!, event = Event(date: now, name: name, process: process(session), folder: session)
            guard id != session else { return sessions[i].events[kind] = event }
            if !sessions[i].agents.contains(where: { $0.id == id }) { sessions[i].agents.append(TaskSession(tool: .codex, id: id)) }
            sessions[i].agents[sessions[i].agents.firstIndex { $0.id == id }!].events[kind] = event
        }
        mutating func kill(_ id: String) { dead.insert(process(id)) }
        mutating func stopAlarms() { for alarm in alarms.ringing { alarms.stop(alarm, now: now) } }
        mutating func wait(_ seconds: Double) {
            let end = now + seconds
            while now < end {
                now += min(5, end.timeIntervalSince(now))
                let report = watch.update(sessions, minutes: preferences.taskMinutes, now: now) { !dead.contains($0.process) }
                (running, waiting) = (report.working.count, report.waiting.count)
                watch.goOn(alarms.update(with: report, now: now))
                let shown: (TaskNotice) -> [FinishedTask] = { how in
                    if how == .banner { return now.timeIntervalSince(banner.date) < 6 ? banner.tasks : [] }
                    return (alarms.ringing + alarms.snoozed).first { $0.baseID == PlannedAlarm.eachTaskID }?.tasks ?? []
                }
                for (how, alarm) in preferences.taskNotices(report, shown: shown, now: now) {
                    let text = "\(alarm.title): \(alarm.body)"
                    if how == .alarm {
                        alarms.makeWay(for: alarm)
                        alarms.ring(alarm)
                        rang.append(text)
                    } else {
                        if alarm.id == PlannedAlarm.eachTaskID { banner = (alarm.tasks ?? [], now) }
                        banners.append(text)
                    }
                }
            }
        }
    }

    @Test func itRingsOnceWhenAllAreDone() {
        var w = World()
        w.add("a", .start); w.wait(60)
        w.add("b", .start); w.wait(60)
        #expect(w.running == 2)
        w.add("a", .stop); w.wait(120)
        #expect(w.running == 1 && w.rang.isEmpty)
        w.add("b", .stop); w.wait(60)
        #expect(w.running == 0 && w.rang == ["All Claude tasks are done: 2 tasks, 4m."])
        // After an answer, the next stretch of work rings again.
        w.stopAlarms()
        w.add("a", .start); w.wait(180); w.add("a", .stop); w.wait(600)
        #expect(w.rang.count == 2 && w.rang[1].hasSuffix("1 task, 3m."))
    }

    @Test func agentsHoldTheAlarmAndCommandsDoNot() {
        var w = World()
        w.add("a", .start); w.wait(10)
        w.add("a", .stop, "Stop", [Self.agent, Self.command]); w.wait(300)
        #expect(w.running == 1 && w.rang.isEmpty)
        // The agent reports back, and Claude starts the next turn by itself.
        w.add("a", .start); w.wait(3)
        w.add("a", .stop, "Stop", [Self.command]); w.wait(20)
        #expect(w.rang == ["All Claude tasks are done: 1 task, 5m. A background command still runs."])
        for (type, holds) in [("workflow", true), ("teammate", true), ("local_agent", true), ("monitor", false), ("MCP task", false)] {
            #expect(Event(date: w.now, name: "Stop", process: 1, tasks: [.init(type: type, status: "running")]).hasAgents == holds)
        }
        #expect(!Event(date: w.now, name: "Stop", process: 1, tasks: [.init(type: "subagent", status: "completed")]).hasAgents)
    }

    @Test func aShortPauseIsNotTheEnd() {
        var w = World()
        w.add("a", .start); w.wait(200)
        w.add("a", .stop); w.wait(4)
        w.add("a", .start); w.wait(100)
        #expect(w.rang.isEmpty)
        w.add("a", .stop); w.wait(20)
        #expect(w.rang == ["All Claude tasks are done: 1 task, 5m."])
    }

    /// A background command ends while the alarm rings, and Claude takes a look at it. The user must not miss the end.
    @Test func aShortTurnDuringTheAlarmRingsAgain() {
        for isAnswered in [false, true] {
            var w = World()
            w.add("a", .start); w.wait(200); w.add("a", .stop, "Stop", [Self.command]); w.wait(60)
            if isAnswered { w.stopAlarms() }
            w.add("a", .start); w.wait(5)
            #expect(w.alarms.ringing.isEmpty)
            w.add("a", .stop); w.wait(60)
            #expect(w.rang.dropFirst() == (isAnswered ? [] : ["All Claude tasks are done: 1 task, 4m."]))
        }
    }

    @Test func shortWorkRingsOnlyWithZeroMinutes() {
        for (minutes, count) in [(2, 0), (0, 1)] {
            var w = World()
            w.preferences.taskMinutes = minutes
            w.wait(20)
            // Starts and ends between two checks.
            w.add("a", .start); w.now += 2; w.add("a", .stop); w.now += 2; w.wait(30)
            #expect(w.rang.count == count)
        }
    }

    @Test func aSessionThatIsGoneDoesNotWorkForever() {
        // The user interrupts or closes it, or it crashes. Then nothing rings, because the user is there, or nothing is done.
        for how in ["interrupt", "end", "crash", "crash with an agent"] {
            var w = World()
            w.add("a", .start); w.wait(300)
            switch how {
            case "interrupt": w.add("a", .stop, "Interrupt")
            case "end": w.add("a", .end, "SessionEnd")
            case "crash": w.kill("a")
            default: w.add("a", .stop, "Stop", [Self.agent]); w.wait(10); w.kill("a")
            }
            w.wait(60)
            #expect(w.running == 0 && w.rang.isEmpty, "\(how)")
        }
        // An error of the service ends a turn too. The user wants to know.
        var failed = World()
        failed.add("a", .start); failed.wait(300); failed.add("a", .stop, "StopFailure"); failed.wait(20)
        #expect(failed.rang == ["All Claude tasks are done: 1 task, 5m. It stopped with an error."])
        // `claude -p` closes right after its answer.
        var print = World()
        print.add("a", .start); print.wait(300); print.add("a", .stop); print.add("a", .end, "SessionEnd"); print.kill("a"); print.wait(20)
        #expect(print.rang.count == 1)
        // The last one finishes after another one crashed.
        var two = World()
        two.add("a", .start); two.add("b", .start); two.wait(100); two.kill("a"); two.wait(100); two.add("b", .stop); two.wait(20)
        #expect(two.rang == ["All Claude tasks are done: 1 task, 3m."])
        // No event for a very long time.
        var silent = World()
        silent.add("a", .start); silent.wait(13 * 3600)
        #expect(silent.running == 0 && silent.rang.isEmpty)
    }

    @Test func earlierWorkDoesNotRing() {
        var w = World()
        // Done before LimitBell opened or connected.
        w.add("a", .start, ago: 900); w.add("a", .stop, ago: 100)
        // Was running at the moment of the connection, so only its end is known.
        w.wait(20); w.add("b", .stop); w.wait(60)
        #expect(w.running == 0 && w.rang.isEmpty)
        // Started while LimitBell was closed, and still runs.
        var open = World()
        open.add("a", .start, ago: 900); open.wait(20)
        #expect(open.running == 1)
        open.add("a", .stop); open.wait(20)
        #expect(open.rang == ["All Claude tasks are done: 1 task, 15m."])
    }

    @Test func eachTaskHasItsOwnChoice() {
        for how in TaskNotice.allCases {
            var w = World()
            w.preferences.eachTaskNotice = how
            w.add("website", .start); w.add("api", .start); w.add("short", .start); w.wait(60)
            w.add("short", .stop); w.wait(120)
            #expect(w.rang + w.banners == [], "shorter than the minimum")
            w.add("website", .stop, "Stop", [Self.agent]); w.wait(60)
            #expect(w.rang + w.banners == [], "an agent still works")
            w.add("website", .start); w.wait(2); w.add("website", .stop); w.wait(30)
            let text = ["Claude finished: website: Worked for 4m."]
            #expect(w.rang == (how == .alarm ? text : []) && w.banners == (how == .banner ? text : []))
            // The last one is also the end of all. It is shown once, and the start value for all is an alarm.
            w.add("api", .stop); w.wait(30)
            #expect(w.rang.last == "All Claude tasks are done: 3 tasks, 4m." && w.rang.count == (how == .alarm ? 2 : 1) && w.banners.count == (how == .banner ? 1 : 0))
            #expect(w.alarms.ringing.map(\.id) == [PlannedAlarm.allTasksID])
        }
    }

    @Test func theLastTaskIsShownOnce() {
        for (each, all, rang, banners) in [(TaskNotice.alarm, TaskNotice.banner, ["All"], []), (.banner, .banner, [], ["All"]), (.banner, .off, [], ["Claude"]),
                                           (.alarm, .off, ["Claude"], []), (.off, .banner, [], ["All"]), (.off, .off, [], [])] as [(TaskNotice, TaskNotice, [String], [String])] {
            var w = World()
            (w.preferences.eachTaskNotice, w.preferences.allTasksNotice) = (each, all)
            w.add("a", .start); w.wait(200); w.add("a", .stop); w.wait(60)
            #expect(w.rang.map { String($0.prefix { $0 != " " }) } == rang && w.banners.map { String($0.prefix { $0 != " " }) } == banners, "\(each) \(all)")
            // A saved alarm rings on after a restart only if it still belongs to a choice.
            #expect(w.alarms.ringing.allSatisfy(w.preferences.wants))
        }
    }

    @Test func tasksThatFinishTogetherAreOneAlarm() {
        for how in [TaskNotice.alarm, .banner] {
            var w = World()
            w.preferences.eachTaskNotice = how
            for id in ["website.1", "website.2", "api", "long"] { w.add(id, .start) }
            w.wait(200)
            w.add("website.1", .stop); w.wait(5); w.add("website.2", .stop); w.add("api", .stop, "StopFailure"); w.wait(5)
            #expect((how == .alarm ? w.rang : w.banners) == ["Claude finished: website: Worked for 3m.", "3 Claude tasks finished: website (2), api. 1 stopped with an error."])
            #expect(w.alarms.ringing.count == (how == .alarm ? 1 : 0))
        }
    }

    /// New work in the same session makes it out of date, new work in another one does not.
    @Test func newWorkChangesTheAlarmForSingleTasks() {
        var w = World()
        w.preferences.eachTaskNotice = .alarm
        for id in ["a", "b", "long"] { w.add(id, .start) }
        w.wait(200)
        w.add("a", .stop); w.add("b", .stop); w.wait(20)
        w.add("c", .start); w.wait(20)
        #expect(w.alarms.ringing.map(\.title) == ["2 Claude tasks finished"])
        // Also while it is snoozed, and after a restart.
        w.alarms.snooze(w.alarms.ringing[0], until: w.now + 600, now: w.now)
        w.add("a", .start); w.wait(5)
        #expect(w.alarms.snoozed.map(\.title) == ["Claude finished: b"] && w.alarms.snoozed[0].fireDate == w.now + 595)
        w.alarms = ActiveAlarms(ringing: w.alarms.ringing, snoozed: w.alarms.snoozed)
        // The short turn does not hide that "a" is done.
        w.add("a", .stop); w.wait(5)
        #expect(w.rang.last == "2 Claude tasks finished: b, a." && w.alarms.snoozed.isEmpty)
        w.add("a", .start); w.add("b", .start); w.wait(5)
        #expect(w.alarms.ringing.isEmpty && w.alarms.plan.isEmpty)
    }

    @Test func manyNamesStayShort() {
        let tasks = (1...8).map { FinishedTask(id: "\($0)", name: $0 == 8 ? "" : "p\($0)", began: Self.zero, date: Self.zero) }
        #expect(PlannedAlarm.finished(tasks, now: Self.zero).body == "p1, p2, p3, p4, p5 and 3 more.")
        #expect(PlannedAlarm.finished([tasks[7]], now: Self.zero).title == "A Claude task finished")
    }

    @Test func waitingRingsOnceForEachQuestion() {
        var w = World()
        w.preferences.waitingNotice = .alarm
        w.add("website", .start); w.wait(30); w.add("website", .wait, "Notification"); w.wait(600)
        #expect(w.waiting == 1 && w.running == 1 && w.rang == ["Claude is waiting for your answer: website."])
        w.add("website", .wait, "Notification"); w.wait(10)
        #expect(w.rang.count == 2)
        w.add("website", .stop); w.wait(20)
        #expect(w.waiting == 0 && w.rang.count == 3 && w.alarms.ringing.map(\.id) == [PlannedAlarm.allTasksID])
        // From before.
        var old = World()
        old.preferences.waitingNotice = .alarm
        old.add("a", .start, ago: 100); old.add("a", .wait, "Notification", ago: 50); old.wait(20)
        #expect(old.waiting == 1 && old.rang.isEmpty)
    }

    /// The order of the events was recorded with Codex 0.172.0.
    @Test func codexHasItsOwnRules() {
        // The turn ends, and an agent goes on. Codex tells nothing else to the session when the agent is done.
        var w = World()
        w.codex("shop", .start); w.wait(60); w.codex("shop~1", .start); w.codex("shop", .stop, "Stop"); w.wait(120)
        #expect(w.running == 1 && w.rang.isEmpty)
        w.codex("shop~1", .stop, "SubagentStop"); w.wait(20)
        #expect(w.rang == ["All Codex tasks are done: 1 task, 3m."])

        // A failed turn has no event. A new try comes some seconds after the failure at most.
        var failed = World()
        failed.codex("shop", .start); failed.wait(200)
        failed.codex("shop", .model, "ModelFailed"); failed.wait(15); failed.codex("shop", .model, "PreModelRequest"); failed.wait(300)
        #expect(failed.running == 1 && failed.rang.isEmpty)
        failed.codex("shop", .model, "ModelFailed"); failed.wait(40)
        #expect(failed.running == 0 && failed.rang == ["All Codex tasks are done: 1 task, 8m. It stopped with an error."])

        // An agent fails, or somebody closes it and Codex does not tell.
        var agents = World()
        agents.codex("shop", .start); agents.codex("shop~1", .start); agents.codex("shop~2", .start)
        agents.codex("shop~1", .model, "PreModelRequest"); agents.wait(200); agents.codex("shop~1", .model, "ModelFailed"); agents.codex("shop", .stop, "Stop"); agents.wait(300)
        #expect(agents.running == 1 && agents.rang.isEmpty)
        agents.wait(3600)
        #expect(agents.running == 0 && agents.rang == ["All Codex tasks are done: 1 task, 3m."])

        for how in ["interrupt", "end", "kill"] {
            var gone = World()
            gone.codex("shop", .start); gone.wait(200)
            switch how {
            case "interrupt": gone.codex("shop", .stop, "Interrupt")
            case "end": gone.codex("shop", .end)
            default: gone.kill("shop")
            }
            gone.wait(30)
            #expect(gone.running == 0 && gone.rang.isEmpty, "\(how)")
        }
    }

    @Test func codexAsks() {
        var w = World()
        w.preferences.waitingNotice = .banner
        w.codex("shop", .start); w.wait(10)
        // Answered soon, and the command is short.
        w.codex("shop", .wait); w.wait(4); w.codex("shop", .model, "PreModelRequest"); w.wait(20)
        #expect(w.waiting == 0 && w.banners.isEmpty)
        // An agent asks, also after the turn of its session.
        w.codex("shop~1", .start); w.codex("shop", .stop, "Stop"); w.wait(5); w.codex("shop~1", .wait); w.wait(60)
        #expect(w.waiting == 1 && w.banners == ["Codex is waiting for your answer: shop."])
        w.add("api", .start); w.wait(5); w.add("api", .wait, "Notification"); w.wait(10)
        #expect(w.banners.last == "Claude and Codex are waiting for your answer: api, shop." || w.banners.last == "Claude and Codex are waiting for your answer: shop, api.")
    }

    @Test func bothToolsTogether() {
        var w = World()
        w.preferences.eachTaskNotice = .banner
        w.add("website", .start); w.codex("shop", .start); w.wait(200)
        w.codex("shop", .stop, "Stop"); w.wait(30)
        #expect(w.running == 1 && w.banners == ["Codex finished: shop: Worked for 3m."] && w.rang.isEmpty)
        w.add("website", .stop); w.wait(30)
        #expect(w.rang == ["All tasks are done: 2 tasks, 3m."])
        #expect(TaskWatch.text(running: [.codex: 1, .claude: 2], connected: TaskTool.allCases) == "2 Claude tasks, 1 Codex task running")
        #expect(TaskWatch.text(running: [:], connected: [.codex]) == "No Codex tasks running" && TaskWatch.text(running: [:], connected: TaskTool.allCases) == "No tasks running")
        // Saved before LimitBell knew Codex tasks.
        let old = Data(#"{"id":"a","name":"website","began":1,"date":2,"hasFailed":true,"hasCommand":false}"#.utf8)
        #expect((try? JSONDecoder().decode(FinishedTask.self, from: old))?.tool == .claude)
        let new = FinishedTask(tool: .codex, id: "b", name: "shop", began: Self.zero, date: Self.zero)
        #expect(try! JSONDecoder().decode(FinishedTask.self, from: JSONEncoder().encode(new)) == new)
        #expect(PlannedAlarm.finished([new, FinishedTask(id: "a", name: "website", began: Self.zero, date: Self.zero)], now: Self.zero).title == "2 tasks finished")
    }

    @Test func aProcessIsRecognizedByItsStart() {
        let own = ProcessInfo.processInfo.processIdentifier
        #expect(TaskSession.isAlive(Event(date: .now, name: "", process: own)))
        // The number belonged to another process before.
        #expect(!TaskSession.isAlive(Event(date: .now - 1e7, name: "", process: own)))
        #expect(!TaskSession.isAlive(Event(date: .now, name: "", process: 99_999_999)))
    }

    @Test func oldAndNewSettingsLoad() throws {
        let old = try JSONDecoder().decode(Preferences.self, from: Data(#"{"snoozeMinutes":7,"accounts":[],"customAlarms":[]}"#.utf8))
        #expect(old.snoozeMinutes == 7 && old.eachTaskNotice == .off && old.allTasksNotice == .alarm && old.waitingNotice == .off && old.taskMinutes == 2)
        var new = old
        (new.eachTaskNotice, new.allTasksNotice, new.waitingNotice, new.taskMinutes) = (.banner, .off, .alarm, 0)
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(new)) == new)
        let bad = try JSONDecoder().decode(Preferences.self, from: Data(#"{"snoozeMinutes":7,"taskMinutes":"x","allTasksNotice":"other"}"#.utf8))
        #expect(bad.snoozeMinutes == 7 && bad.taskMinutes == 2 && bad.allTasksNotice == .alarm)
        // An alarm saved by an older version, and one for tasks.
        let saved = try JSONDecoder().decode([PlannedAlarm].self, from: Data(#"[{"id":"custom.1","title":"t","body":"b","fireDate":1}]"#.utf8))
        #expect(saved.count == 1 && saved[0].tasks == nil)
        let alarm = PlannedAlarm.finished([FinishedTask(id: "a", name: "website", began: Self.zero, date: Self.zero)], now: .now)
        #expect(try JSONDecoder().decode(PlannedAlarm.self, from: JSONEncoder().encode(alarm)).tasks == alarm.tasks)
        // No account owns this alarm, but it stays until it is answered.
        var alarms = ActiveAlarms(ringing: [alarm])
        alarms.keepOnly(owners: [])
        #expect(alarms.takeDue(now: .now).count == 1)
        #expect(!new.wants(alarm.snoozed(until: .now)))
    }
}

@MainActor struct TaskHookTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "limitbell-hooks-\(UUID().uuidString)")

    private func make(_ settings: String?, _ tool: TaskTool = .claude) throws -> TaskHooks {
        let hooks = TaskHooks(tool: tool, loginFolder: root.appending(path: "login"), dataDirectory: root.appending(path: "It's data"))
        try FileManager.default.createDirectory(at: hooks.file.folder, withIntermediateDirectories: true)
        if let settings { try Data(settings.utf8).write(to: hooks.file.url) }
        return hooks
    }

    /// As Claude Code does it: a shell runs the command, and the input comes through a pipe.
    private func run(_ hooks: TaskHooks, _ event: String, _ input: String) throws -> String {
        let process = Process(), pipe = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", hooks.command(event)]
        process.environment = ["CLAUDE_PROJECT_DIR": "/Users/someone/SECRET/My shop\nåäö $(x)"]
        (process.standardInput, process.standardOutput, process.standardError) = (pipe, output, output)
        try process.run()
        pipe.fileHandleForWriting.write(Data(input.utf8))
        try pipe.fileHandleForWriting.close()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return text
    }

    @Test(arguments: TaskTool.allCases) func connectKeepsEverythingElse(_ tool: TaskTool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let original = #"{"model":"opus","n":1.5,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"x","args":["1"]}]}]}}"#
        let hooks = try make(original, tool), before = try hooks.file.read() as NSDictionary
        #expect(hooks.status == .notConnected)
        try hooks.connect()
        try hooks.connect()
        #expect(hooks.status == .connected)
        let settings = try hooks.file.read(), all = try #require(settings["hooks"] as? [String: [[String: Any]]])
        #expect(settings["model"] as? String == "opus" && all["Stop"]?.count == 2 && all["PreToolUse"]?.count == 1 && all["Interrupt"]?.count == 1)
        let backups = try FileManager.default.contentsOfDirectory(at: hooks.file.folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "bak" }
        #expect(try backups.count == 1 && String(contentsOf: backups[0], encoding: .utf8) == original)
        // An entry that is missing counts as not connected, and Connect does not add the others twice.
        var broken = settings
        broken["hooks"] = all.filter { $0.key != "Interrupt" }
        try hooks.file.write(broken)
        #expect(hooks.status == .notConnected)
        try hooks.connect()
        #expect(try hooks.file.read() as NSDictionary == settings as NSDictionary)
        try hooks.disconnect()
        #expect(try hooks.file.read() as NSDictionary == before && hooks.status == .notConnected)
    }

    @Test(arguments: TaskTool.allCases) func unreadableSettingsStay(_ tool: TaskTool) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for text in ["{ not json", "[1]", #"{"hooks":"mine"}"#, #"{"hooks":{"Stop":{"a":1}}}"#] {
            let hooks = try make(text, tool)
            #expect(hooks.status == .unreadableSettings)
            #expect(throws: ToolSettingsFile.Problem.self) { try hooks.connect() }
            #expect(throws: ToolSettingsFile.Problem.self) { try hooks.disconnect() }
            #expect(try String(contentsOf: hooks.file.url, encoding: .utf8) == text)
        }
        try FileManager.default.removeItem(at: root)
        let none = try make(nil, tool)
        try none.connect()
        try none.disconnect()
        #expect(try none.file.read().isEmpty)
    }

    @Test func theScriptWritesOnlyWhatIsNeeded() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let hooks = try make("{}")
        // Without the script, nothing happens.
        #expect(try run(hooks, "Stop", "{}").isEmpty)
        try hooks.connect()
        func load() -> TaskSession? { TaskSession.load(from: hooks.eventsURL, tool: hooks.tool).first { $0.id == "abc-1" } }
        // The texts contain the names of the fields, line breaks and shell signs.
        let secret = #"SECRET $(touch x) `y` {\"session_id\":\"wrong\",\"agent_id\":\"no\"} \"background_tasks\":[] åäö\n"#
        #expect(try run(hooks, "UserPromptSubmit", #"{"session_id":"abc-1","prompt":"\#(secret)"}"#).isEmpty)
        #expect(load()?.events[.start]?.name == "UserPromptSubmit" && load()?.events[.start]?.process == ProcessInfo.processInfo.processIdentifier)
        #expect(load()?.name == "My shop åäö $(x)")
        #expect(abs(load()?.events[.start]?.date.timeIntervalSinceNow ?? 99) < 5)
        // As Claude Code 2.1.353 sends it.
        let tasks = #"[{"id":"a1","type":"subagent","status":"running","description":"\#(secret)","agent_type":"general-purpose"},{"id":"b1","type":"shell","status":"running","description":null,"command":"sleep 25"}]"#
        #expect(try run(hooks, "Stop", #"{"session_id":"abc-1","hook_event_name":"Stop","last_assistant_message":"\#(secret)","background_tasks":\#(tasks),"session_crons":[]}"#).isEmpty)
        #expect(load()?.events[.stop]?.tasks == [.init(type: "subagent", status: "running"), .init(type: "shell", status: "running")])
        // An agent inside the session changes nothing.
        #expect(try run(hooks, "Stop", #"{"session_id":"abc-1","agent_id":"a1","background_tasks":[]}"#).isEmpty)
        #expect(load()?.events[.stop]?.tasks.count == 2)
        #expect(try run(hooks, "Stop", #"{"session_id":"abc-1","background_tasks":[]}"#).isEmpty && load()?.events[.stop]?.tasks == [])
        // A task in the list with the same fields as the session.
        #expect(try run(hooks, "Stop", #"{"session_id":"abc-1","background_tasks":[{"session_id":"x","agent_id":"t1","type":"teammate","status":"running"}]}"#).isEmpty)
        #expect(load()?.events[.stop]?.tasks == [.init(type: "teammate", status: "running")])
        // An event that comes late does not replace a newer one.
        let file = hooks.eventsURL.appending(path: "abc-1.stop")
        try Data("9999999999.5 Interrupt 1\n".utf8).write(to: file)
        _ = try run(hooks, "Stop", #"{"session_id":"abc-1","background_tasks":[]}"#)
        #expect(load()?.events[.stop]?.name == "Interrupt")
        for (event, input) in [("Notification", #"{"session_id":"abc-1","message":"SECRET","notification_type":"permission_prompt"}"#), ("SessionEnd", #"{"session_id":"abc-1"}"#), ("Stop", #"{"session_id":"../x"}"#), ("Stop", "")] {
            #expect(try run(hooks, event, input).isEmpty)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: hooks.eventsURL.path)
        #expect(names.sorted() == ["abc-1.end", "abc-1.start", "abc-1.stop", "abc-1.wait"])
        for name in names { #expect(try !String(contentsOf: hooks.eventsURL.appending(path: name), encoding: .utf8).contains("SECRET")) }
    }

    /// With what Codex 0.172.0 sends, in its order.
    @Test func theCodexScriptWritesOnlyWhatIsNeeded() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let hooks = try make(nil, .codex)
        try hooks.connect()
        #expect(hooks.file.url.lastPathComponent == "hooks.json")
        func load() throws -> TaskSession { try #require(TaskSession.load(from: hooks.eventsURL, tool: .codex).first) }
        let secret = #"SECRET {\"session_id\":\"wrong\",\"agent_id\":\"no\",\"status\":\"failed\"} \"tool_input\" $(touch x)\n"#
        let head = #""session_id":"abc-1","turn_id":"t","transcript_path":null,"cwd":"/Users/x/SECRET/My \"shop\" åäö""#
        #expect(try run(hooks, "UserPromptSubmit", #"{\#(head),"hook_event_name":"UserPromptSubmit","prompt":"\#(secret)"}"#).isEmpty)
        #expect(try load().events.keys.sorted { $0.rawValue < $1.rawValue } == [.start] && load().name == #"My "shop" åäö"# && load().agents.isEmpty)
        #expect(try run(hooks, "SubagentStart", #"{\#(head),"agent_id":"ag-2","agent_type":"default"}"#).isEmpty)
        #expect(try load().agents.map(\.id) == ["abc-1~ag-2"] && load().agents[0].events[.start]?.name == "SubagentStart")
        // The input of a tool has the names of the fields.
        #expect(try run(hooks, "PermissionRequest", #"{\#(head),"tool_name":"x","tool_input":{"agent_id":"ag-3","cmd":"\#(secret)"}}"#).isEmpty)
        #expect(try load().events[.wait]?.name == "PermissionRequest" && load().agents.count == 1)
        for (status, name) in [("completed", "PostModelRequest"), ("failed", "ModelFailed")] {
            #expect(try run(hooks, "PostModelRequest", #"{"kind":"sampling","attempt_number":1,\#(head),"status":"\#(status)","error":"\#(secret)"}"#).isEmpty)
            #expect(try load().events[.model]?.name == name)
        }
        // What Codex reads at the end of a turn: nothing.
        for event in ["Stop", "SubagentStop", "Interrupt", "SessionEnd"] { #expect(try run(hooks, event, #"{\#(head),"last_assistant_message":"\#(secret)"}"#).isEmpty) }
        let names = try FileManager.default.contentsOfDirectory(atPath: hooks.eventsURL.path)
        #expect(names.sorted() == ["abc-1.end", "abc-1.model", "abc-1.start", "abc-1.stop", "abc-1.wait", "abc-1~ag-2.start"])
        for name in names { #expect(try !String(contentsOf: hooks.eventsURL.appending(path: name), encoding: .utf8).contains("SECRET")) }
        // All files of a session go together, some time after its end.
        let sessions = TaskSession.load(from: hooks.eventsURL, tool: .codex)
        TaskSession.cleanUp(sessions, in: hooks.eventsURL, now: .now + 60)
        #expect(TaskSession.load(from: hooks.eventsURL, tool: .codex).count == 1)
        TaskSession.cleanUp(sessions, in: hooks.eventsURL, now: .now + 700)
        #expect(TaskSession.load(from: hooks.eventsURL, tool: .codex).isEmpty)
    }

    /// Codex asks the user again to trust a hook that has changed, also after a change of its place. A new version must not change these.
    @Test func theCodexCommandsStayTheSame() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let hooks = try make(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine"}]}]}}"#, .codex)
        try hooks.connect()
        let all = try #require(try hooks.file.read()["hooks"] as? [String: [[String: Any]]])
        #expect(all.keys.sorted() == ["Interrupt", "PermissionRequest", "PostModelRequest", "PreModelRequest", "SessionEnd", "Stop", "SubagentStart", "SubagentStop", "UserPromptSubmit"])
        let stop = try #require(all["Stop"]), path = hooks.scriptURL.path.shellQuoted
        #expect((stop[0]["hooks"] as? [[String: String]])?[0]["command"] == "mine")
        #expect((stop[1]["hooks"] as? [NSDictionary]) == [["type": "command", "command": "[ ! -r \(path) ] || exec /bin/zsh -f \(path) Stop"]])
        #expect((all["UserPromptSubmit"]?[0]["hooks"] as? [NSDictionary]) == [["type": "command", "command": "[ ! -r \(path) ] || exec /bin/zsh -f \(path) UserPromptSubmit", "async": true, "timeout": 10]])
    }
}

/// Which login folders Settings > Tasks shows, and which ones lose their connection. The usual folders are real, so nothing here connects them.
@MainActor struct TaskFolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "limitbell-folders-\(UUID().uuidString)")
    private var data: URL { root.appending(path: "data") }

    private func rows(_ p: Preferences) -> [String] { p.taskHooks(data).map { ($0.file.url.path as NSString).abbreviatingWithTildeInPath } }
    private func hooks(_ tool: TaskTool, _ folder: String) -> TaskHooks {
        TaskHooks(tool: tool, loginFolder: Account(provider: tool == .claude ? .claude : .codex, folder: folder).folderURL!, dataDirectory: data)
    }
    private func preferences(_ accounts: Account...) -> Preferences {
        var p = Preferences()
        p.accounts = accounts
        return p
    }

    @Test func theUsualFoldersAreAlwaysThere() {
        let usual = ["~/.claude/settings.json", "~/.codex/hooks.json"]
        #expect(rows(preferences()) == usual)
        #expect(rows(preferences(Account(provider: .gemini))) == usual)
        #expect(rows(preferences(Account(provider: .claude), Account(provider: .codex), Account(provider: .chatGPT))) == usual)
        // The usual one comes first, also if the account in it is not the first one. Each folder has one row.
        let work = Account(provider: .claude, folder: "~/.claude-work"), codex = Account(provider: .codex, folder: "~/.codex-work")
        #expect(rows(preferences(work)) == ["~/.claude/settings.json", "~/.claude-work/settings.json", "~/.codex/hooks.json"])
        #expect(rows(preferences(work, Account(provider: .claude), codex, work)) == ["~/.claude/settings.json", "~/.claude-work/settings.json", "~/.codex/hooks.json", "~/.codex-work/hooks.json"])
        #expect(preferences(work, codex).taskHooks(data).map(\.isUsual) == [true, false, true, false])
    }

    @Test func theTitleNamesTheAccounts() {
        func titles(_ p: Preferences) -> [String] { p.taskHooks(data).map(p.title) }
        #expect(titles(preferences()) == ["Claude Code", "Codex"])
        #expect(titles(preferences(Account(provider: .claude), Account(provider: .claude, folder: "~/.claude-work"))) == ["Claude Code", "Claude Code", "Codex"])
        var p = preferences(Account(provider: .claude, name: "Work", folder: "~/.claude-work"), Account(provider: .claude, name: "Private"), Account(provider: .codex, name: "Private"))
        #expect(titles(p) == ["Claude Code – Private", "Claude Code – Work", "Codex – Private"])
        // Several accounts in one folder, in the order of the list. One has no name, and one the same name.
        p.accounts += [Account(provider: .chatGPT, name: "Private"), Account(provider: .chatGPT), Account(provider: .chatGPT, name: "Team"), Account(provider: .gemini, name: "Home")]
        #expect(titles(p) == ["Claude Code – Private", "Claude Code – Work", "Codex – Private, Team"])
        p.accounts[0].name = "Office"
        #expect(titles(p)[1] == "Claude Code – Office")
    }

    @Test(arguments: TaskTool.allCases) func theUsualFolderStaysConnected(_ tool: TaskTool) {
        let provider = tool.usualAccount.provider, usual = hooks(tool, provider.defaultFolder!), work = hooks(tool, "~/.other-login")
        var p = preferences(Account(provider: provider))
        // The account moves away, and back.
        p.accounts[0].folder = "~/.other-login"
        #expect(p.unusedTasks([usual: .connected, work: .notConnected], data).isEmpty)
        p.accounts[0].folder = nil
        #expect(p.unusedTasks([usual: .connected, work: .connected], data) == [work])
        // Two accounts, and one of them goes.
        p.accounts.append(Account(provider: provider, folder: "~/.other-login"))
        #expect(p.unusedTasks([usual: .connected, work: .connected], data).isEmpty)
        p.accounts.removeFirst()
        #expect(p.unusedTasks([usual: .connected, work: .connected], data).isEmpty)
        // The last one goes.
        p.accounts = []
        #expect(p.unusedTasks([usual: .connected, work: .connected], data) == [work])
        #expect(p.unusedTasks([usual: .connected, work: .notConnected], data).isEmpty)
    }

    /// With real files: only the hooks of LimitBell go, and a file that another login shares stays connected.
    @Test func anUnusedFolderLosesOnlyItsOwnHooks() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default, first = hooks(.claude, root.path + "/first"), link = hooks(.claude, root.path + "/link")
        for folder in [first, link].map(\.file.folder) { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data(#"{"model":"opus"}"#.utf8).write(to: first.file.url)
        try fm.createSymbolicLink(at: link.file.url, withDestinationURL: first.file.url)
        try first.connect()
        var p = preferences(Account(provider: .claude, folder: root.path + "/first"), Account(provider: .claude, folder: root.path + "/link"))
        func disconnect() throws {
            let status = [first: first.status, link: link.status]
            for hooks in p.unusedTasks(status, data) { try hooks.disconnect() }
        }
        p.accounts.removeLast()
        try disconnect()
        #expect(first.status == .connected)
        p.accounts = []
        try disconnect()
        #expect(try first.status == .notConnected && first.file.read() as NSDictionary == ["model": "opus"])
    }

    /// Saved by 1.0.1: the only account has a second login folder, and the tasks are connected there.
    @Test func settingsOfVersion101ShowTheGap() throws {
        let saved = #"{"accounts":[{"fiveHourAlarm":{"isEnabled":true,"minutesBefore":15},"folder":"~\/.claude-work","id":"00000000-0000-0000-0000-000000000001","isAutomatic":true,"manual":{"fiveHourEnabled":false,"fiveHourReset":-63114076800,"hour":9,"minute":0,"weekday":2,"weeklyEnabled":false},"name":"Work","provider":"claude","showsInMenuBar":true,"weeklyAlarm":{"isEnabled":false,"minutesBefore":0}}],"allTasksNotice":"alarm","customAlarms":[],"eachTaskNotice":"off","menuBarStyle":"percent","ringUntilStopped":false,"snoozeMinutes":10,"soundName":"Ping","taskMinutes":2,"waitingNotice":"banner"}"#
        let p = try JSONDecoder().decode(Preferences.self, from: Data(saved.utf8))
        #expect(p.accounts.count == 1 && p.accounts[0].name == "Work" && p.accounts[0].fiveHourAlarm.isEnabled && p.waitingNotice == .banner)
        let all = p.taskHooks(data), usual = all[0], work = all[1], codex = all[2]
        #expect(rows(p) == ["~/.claude/settings.json", "~/.claude-work/settings.json", "~/.codex/hooks.json"])
        var state = SettingsState(preferences: p, dataDirectory: data)
        func gaps(_ status: ToolSettingsFile.Connection...) -> [Bool] {
            state.taskStatus = Dictionary(uniqueKeysWithValues: zip(all, status))
            return all.map(state.missesApp)
        }
        #expect(p.unusedTasks([usual: .notConnected, work: .connected, codex: .notConnected], data).isEmpty)
        #expect(gaps(.notConnected, .connected, .notConnected) == [true, false, false])
        // Nothing to say if all is connected, if nothing is, or if the tool has no usual folder.
        #expect(gaps(.connected, .connected, .notConnected) == [false, false, false])
        #expect(gaps(.connected, .notConnected, .notConnected) == [false, false, false])
        #expect(gaps(.notConnected, .notConnected, .connected) == [false, false, false])
        #expect(gaps(.folderMissing, .connected, .notConnected) == [false, false, false])
    }
}
