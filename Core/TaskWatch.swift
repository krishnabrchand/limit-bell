import Darwin
import Foundation

/// How LimitBell tells the user about a task of Claude Code or Codex.
enum TaskNotice: String, Codable, CaseIterable, Identifiable {
    /// A banner is silent and goes away by itself.
    case off, banner, alarm
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// One session of Claude Code or Codex, from the start of its work to its end.
struct FinishedTask: Codable, Equatable, Identifiable {
    var tool = TaskTool.claude
    var id: String
    /// The name of the project folder. Empty if it is not known.
    var name: String
    var began: Date
    var date: Date
    var hasFailed = false
    /// One of its background commands still ran.
    var hasCommand = false
}

/// What the hook script has last written about one session of Claude Code or Codex, or about one agent of a Codex session.
struct TaskSession: Equatable {
    nonisolated struct Event: Equatable {
        var date: Date
        var name: String
        var process: Int32
        /// The last part of the path of the project folder.
        var folder = ""
        /// The background tasks at that moment. Claude Code lists only those that still run, and Codex lists none.
        var tasks: [Task] = []

        /// An agent, a workflow or a teammate works for the session. A command can run forever, for example a server.
        var hasAgents: Bool { tasks.contains { $0.isActive && $0.isAgent } }
        var hasCommands: Bool { tasks.contains { $0.isActive && !$0.isAgent } }
    }

    nonisolated struct Task: Equatable {
        var type: String
        var status: String
        var isAgent: Bool { ["agent", "workflow", "teammate"].contains { type.lowercased().contains($0) } }
        /// Only "running" was seen. The other words are a precaution.
        var isActive: Bool { !["completed", "failed", "killed", "stopped", "cancelled", "canceled", "idle"].contains(status.lowercased()) }
    }

    /// `model` is a request to the model, only for Codex.
    enum Kind: String, CaseIterable { case start, stop, end, wait, model }
    enum Ending { case finished, failed, stopped }

    var tool = TaskTool.claude
    var id: String
    var events: [Kind: Event] = [:]
    /// Only for Codex. Claude Code tells at the end of a turn which agents still work.
    var agents: [TaskSession] = []

    private var newest: Event? { events.values.max { $0.date < $1.date } }
    private var newestOfAll: Event? { ([self] + agents).compactMap(\.newest).max { $0.date < $1.date } }
    var name: String { (newest ?? newestOfAll)?.folder ?? "" }

    /// The user has sent something, and the tool has not finished its turn. Also while it waits for an answer.
    private var isInTurn: Bool { events[.start].map { $0.date > events[.stop]?.date ?? .distantPast } ?? false }

    /// Codex has no event for a turn that fails. Before it tries again, it tells about the new request, some seconds later at most.
    private func failure(_ now: Date) -> Date? {
        guard isInTurn, let model = events[.model], model.name == "ModelFailed", let start = events[.start],
              model.date > start.date, now.timeIntervalSince(model.date) > 20 else { return nil }
        return model.date
    }

    /// Closed, crashed, or silent for so long that something is wrong.
    private func isGone(_ now: Date, _ isAlive: (Event) -> Bool) -> Bool {
        guard let last = newestOfAll else { return true }
        return newest != nil && newest == events[.end] || now.timeIntervalSince(last.date) > 12 * 3600 || !isAlive(last)
    }

    func isWorking(_ now: Date, _ isAlive: (Event) -> Bool) -> Bool {
        // Codex does not tell when an agent is closed during its work. One that works asks the model again and again.
        let hasAgent = agents.contains { $0.isInTurn && $0.failure(now) == nil && now.timeIntervalSince($0.newest?.date ?? now) < 3600 }
        return (isInTurn && failure(now) == nil || hasAgent || events[.stop]?.hasAgents == true) && !isGone(now, isAlive)
    }

    /// The time of a question without an answer. Claude Code tells about it after some seconds. Codex tells at once, but not when it gets
    /// the answer, only when it goes on after the command.
    func question(_ now: Date, _ isAlive: (Event) -> Bool) -> Date? {
        guard isWorking(now, isAlive) else { return nil }
        return ([self] + agents).compactMap { part -> Date? in
            guard part.isInTurn, let wait = part.events[.wait]?.date, let start = part.events[.start]?.date, wait > start else { return nil }
            if tool == .codex, part.newest?.date != wait || now.timeIntervalSince(wait) < 6 { return nil }
            return wait
        }.max()
    }

    /// When the work ended, and how. Only for a session that does not work any more.
    func ending(_ now: Date) -> (date: Date, how: Ending) {
        if let failure = failure(now) { return (failure, .failed) }
        guard !isInTurn, let stop = events[.stop], !stop.hasAgents else {
            // The end can be an old one, from before the session was opened again.
            let end = events[.end]?.date ?? .distantPast
            return (end > events[.start]?.date ?? .distantPast ? end : now, .stopped)
        }
        let last = agents.compactMap { $0.failure(now) ?? $0.events[.stop]?.date }.max() ?? stop.date
        return (max(stop.date, last), stop.name == "Stop" ? .finished : stop.name == "StopFailure" ? .failed : .stopped)
    }

    /// The process that sent the event still runs. Another one can have the same number later, but it started after the event.
    nonisolated static func isAlive(_ event: Event) -> Bool {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, event.process]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_stat != UInt8(SZOMB) else { return false }
        let start = info.kp_proc.p_starttime
        return Double(start.tv_sec) + Double(start.tv_usec) / 1e6 <= event.date.timeIntervalSince1970 + 1
    }

    /// The files of an agent have the ids of the session and of the agent in their names, with "~" between them.
    static func load(from folder: URL, tool: TaskTool) -> [TaskSession] {
        var sessions: [String: TaskSession] = [:], agents: [String: TaskSession] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let url = folder.appending(path: name)
            guard let kind = Kind(rawValue: url.pathExtension), let text = try? String(contentsOf: url, encoding: .utf8), let event = parse(text) else { continue }
            let id = url.deletingPathExtension().lastPathComponent, session = String(id.prefix { $0 != "~" })
            if id != session { agents[id, default: TaskSession(tool: tool, id: id)].events[kind] = event }
            else { sessions[id, default: TaskSession(tool: tool, id: id)].events[kind] = event }
        }
        for (id, agent) in agents {
            let session = String(id.prefix { $0 != "~" })
            sessions[session, default: TaskSession(tool: tool, id: session)].agents.append(agent)
        }
        return sessions.values.sorted { $0.id < $1.id }
    }

    static func parse(_ text: String) -> Event? {
        let lines = text.split(separator: "\n"), first = lines.first?.split(separator: " ", maxSplits: 3) ?? []
        guard first.count >= 3, let time = Double(first[0]), let process = Int32(first[2]) else { return nil }
        let tasks = lines.dropFirst().map { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return Task(type: parts[0], status: parts.count > 1 ? parts[1] : "")
        }
        return Event(date: Date(timeIntervalSince1970: time), name: String(first[1]), process: process,
                     folder: first.count > 3 ? String(first[3]) : "", tasks: tasks)
    }

    /// Removes the files of sessions that are gone, some time after they were last needed.
    static func cleanUp(_ sessions: [TaskSession], in folder: URL, now: Date, isAlive: (Event) -> Bool = isAlive) {
        for session in sessions where !session.isWorking(now, isAlive) {
            guard let newest = session.newestOfAll, now.timeIntervalSince(newest.date) > 600, session.isGone(now, isAlive) else { continue }
            for part in [session] + session.agents { for kind in part.events.keys {
                try? FileManager.default.removeItem(at: folder.appending(path: "\(part.id).\(kind.rawValue)"))
            } }
        }
    }
}

/// Finds out when a session is done, and when all are. It counts only what it has seen since LimitBell opened, or since the user connected.
/// So it reports no work that ended before.
struct TaskWatch {
    /// Claude often starts the next turn by itself, for example when an agent reports back.
    static let pause: TimeInterval = 5

    struct Report {
        /// The sessions that work now, also while they wait for an answer.
        var working: [String: TaskTool] = [:]
        /// Those that wait.
        var waiting: [(tool: TaskTool, name: String)] = []
        /// There is a new question since the last check.
        var hasQuestion = false
        /// Done since the last check, the oldest first.
        var finished: [FinishedTask] = []
        /// Now all are done: every task since the last quiet moment, and how long all of it took.
        var all: (tasks: [FinishedTask], length: TimeInterval)?
        var hasCommand = false
    }

    private struct Part {
        var tool: TaskTool
        var name = ""
        /// The start of its first work since the last quiet moment.
        var began: Date
        /// The start of the work that is not reported yet.
        var start: Date?
        /// Nil while it works.
        var end: (date: Date, how: TaskSession.Ending)?
    }

    private var checked: Date
    private let begin: Date
    /// The last question of each session.
    private var questions: [String: Date] = [:]
    /// The sessions that have worked since the last quiet moment.
    private var parts: [String: Part] = [:]

    init(now: Date) { (checked, begin) = (now, now) }

    /// `minutes`: shorter work is not reported.
    mutating func update(_ sessions: [TaskSession], minutes: Int, now: Date, isAlive: (TaskSession.Event) -> Bool = TaskSession.isAlive) -> Report {
        var report = Report(), commands: Set<String> = []
        for session in sessions {
            let start = session.events[.start]?.date, stop = session.events[.stop], isWorking = session.isWorking(now, isAlive)
            if let stop, stop.hasCommands, isAlive(stop) { commands.insert(session.id) }
            // A short task can start and end between two checks. Its file can come a little late.
            let isNew = start.map { $0 > checked - 2 } ?? false
            guard isWorking || isNew || parts[session.id] != nil else { continue }
            var part = parts[session.id] ?? Part(tool: session.tool, began: start ?? stop?.date ?? now)
            part.name = session.name
            if isWorking || part.end.map({ start ?? .distantPast > $0.date }) ?? true {
                part.start = part.start ?? start ?? part.began
                part.end = isWorking ? nil : session.ending(now)
            }
            parts[session.id] = part
            if isWorking { report.working[session.id] = session.tool }
            guard let question = session.question(now, isAlive) else { continue }
            report.waiting.append((session.tool, session.name))
            if question > questions[session.id] ?? begin { (report.hasQuestion, questions[session.id]) = (true, question) }
        }
        checked = now
        // Its files are gone.
        for (id, part) in parts where part.end == nil && !sessions.contains(where: { $0.id == id }) { parts[id]?.end = (now, .stopped) }

        report.hasCommand = !commands.isEmpty
        let shortest = Double(minutes * 60)
        func task(_ id: String, _ part: Part, since start: Date) -> FinishedTask? {
            guard let end = part.end, end.how != .stopped else { return nil }
            return FinishedTask(tool: part.tool, id: id, name: part.name, began: start, date: end.date, hasFailed: end.how == .failed, hasCommand: commands.contains(id))
        }
        for (id, part) in parts {
            guard let start = part.start, let end = part.end, now.timeIntervalSince(end.date) >= Self.pause else { continue }
            parts[id]?.start = nil
            if let task = task(id, part, since: start), end.date.timeIntervalSince(start) >= shortest { report.finished.append(task) }
        }
        report.finished.sort { $0.date < $1.date }

        guard report.working.isEmpty, let began = parts.values.map(\.began).min(), let last = parts.values.compactMap(\.end).max(by: { $0.date < $1.date }),
              now.timeIntervalSince(last.date) >= Self.pause else { return report }
        // If the user has just stopped or closed the last one, they know.
        let length = last.date.timeIntervalSince(began)
        if last.how != .stopped, length >= shortest {
            report.all = (parts.compactMap { task($0, $1, since: $1.began) }.sorted { $0.date < $1.date }, length)
        }
        parts = [:]
        return report
    }

    /// When something can change without a new file. All rules about time count from an event, so nothing changes between these moments.
    func nextCheck(_ sessions: [TaskSession], after now: Date) -> Date? {
        let events = sessions.flatMap { [$0] + $0.agents }.flatMap(\.events.values).map(\.date)
        let moments = events.flatMap { date in [Self.pause, 6, 20, 600, 3600, 12 * 3600].map { date + $0 } } + parts.values.compactMap { $0.end.map { $0.date + Self.pause } }
        // Some rules begin just after the moment.
        return moments.map { $0 + 0.01 }.filter { $0 > now }.min()
    }

    /// These tasks were done, but new work has started before the user has answered their alarm. Old and new work count as one.
    /// So the end rings again, even after a short turn.
    mutating func goOn(_ tasks: [FinishedTask]) {
        for task in tasks {
            var part = parts[task.id] ?? Part(tool: task.tool, name: task.name, began: task.began, end: (task.date, task.hasFailed ? .failed : .finished))
            part.began = min(part.began, task.began)
            part.start = part.start.map { min($0, task.began) }
            parts[task.id] = part
        }
    }

    /// For the panel: "No tasks running" or "2 Claude tasks, 1 Codex task running".
    static func text(running: [TaskTool: Int], connected: [TaskTool]) -> String {
        func tasks(_ count: Int, _ tool: TaskTool) -> String { "\(count) \(tool.name) \(count == 1 ? "task" : "tasks")" }
        let parts = TaskTool.allCases.compactMap { tool in running[tool].map { tasks($0, tool) } }
        if parts.isEmpty { return connected.count == 1 ? "No \(connected[0].name) tasks running" : "No tasks running" }
        return parts.joined(separator: ", ") + " running"
    }
}

extension PlannedAlarm {
    static let eachTaskID = "tasks.each", allTasksID = "tasks.done", waitingID = "tasks.waiting"

    /// One alarm for one or more tasks, so that they do not become a pile.
    static func finished(_ tasks: [FinishedTask], now: Date) -> PlannedAlarm {
        var alarm = PlannedAlarm(id: eachTaskID, title: "\(tasks.count) \(kind(tasks))tasks finished", body: names(tasks.map(\.name)) + ".", fireDate: now, tasks: tasks)
        if tasks.count == 1 {
            alarm.title = tasks[0].name.isEmpty ? "A \(tasks[0].tool.name) task finished" : "\(tasks[0].tool.name) finished: \(tasks[0].name)"
            alarm.body = "Worked for \(length(tasks[0].date.timeIntervalSince(tasks[0].began)))."
        }
        alarm.body += notes(tasks, hasCommand: tasks.contains(where: \.hasCommand))
        return alarm
    }

    static func allDone(_ tasks: [FinishedTask], length: TimeInterval, hasCommand: Bool, now: Date) -> PlannedAlarm {
        PlannedAlarm(id: allTasksID, title: "All \(kind(tasks))tasks are done",
                     body: "\(tasks.count) \(tasks.count == 1 ? "task" : "tasks"), \(self.length(length))." + notes(tasks, hasCommand: hasCommand), fireDate: now, tasks: tasks)
    }

    static func waiting(_ tasks: [(tool: TaskTool, name: String)], now: Date) -> PlannedAlarm {
        let tools = TaskTool.allCases.filter { tool in tasks.contains { $0.tool == tool } }.map(\.name)
        return PlannedAlarm(id: waitingID, title: "\(tools.joined(separator: " and ")) \(tools.count == 1 ? "is" : "are") waiting for your answer",
                            body: names(tasks.map(\.name)) + ".", fireDate: now)
    }

    /// "Claude " or "Codex ". Empty if both are there.
    private static func kind(_ tasks: [FinishedTask]) -> String {
        guard let tool = tasks.first?.tool, tasks.allSatisfy({ $0.tool == tool }) else { return "" }
        return tool.name + " "
    }

    private static func length(_ seconds: TimeInterval) -> String { seconds < 60 ? "less than a minute" : Format.duration(minutes: Int(seconds / 60)) }

    private static func notes(_ tasks: [FinishedTask], hasCommand: Bool) -> String {
        let failed = tasks.count(where: \.hasFailed)
        return (failed == 0 ? "" : tasks.count == 1 ? " It stopped with an error." : " \(failed) stopped with an error.") + (hasCommand ? " A background command still runs." : "")
    }

    /// "website (2), api and 3 more". Several sessions can work in the same folder.
    private static func names(_ all: [String]) -> String {
        var counts: [(name: String, count: Int)] = []
        for name in all.map({ $0.isEmpty ? "unknown project" : $0 }) {
            if let i = counts.firstIndex(where: { $0.name == name }) { counts[i].count += 1 } else { counts.append((name, 1)) }
        }
        let rest = counts.dropFirst(5).reduce(0) { $0 + $1.count }
        return counts.prefix(5).map { $0.count > 1 ? "\($0.name) (\($0.count))" : $0.name }.joined(separator: ", ") + (rest > 0 ? " and \(rest) more" : "")
    }
}

extension ActiveAlarms {
    /// New work in a session takes it out of the alarm for single tasks. Any new work ends the alarm for all of them. The alarm for a
    /// question goes when no task waits any more. Returns the tasks that count again, because the user has not answered their alarm.
    mutating func update(with report: TaskWatch.Report, now: Date) -> [FinishedTask] {
        var again: [FinishedTask] = []
        updateTasks { alarm in
            let tasks = alarm.tasks ?? []
            switch alarm.baseID {
            case PlannedAlarm.allTasksID:
                if report.working.isEmpty { return alarm }
                again += tasks
                return nil
            case PlannedAlarm.eachTaskID:
                let left = tasks.filter { report.working[$0.id] == nil }
                if left.count == tasks.count { return alarm }
                again += tasks.filter { report.working[$0.id] != nil }
                if left.isEmpty { return nil }
                var new = PlannedAlarm.finished(left, now: alarm.fireDate)
                new.id = alarm.id
                return new
            default: return report.waiting.isEmpty ? nil : alarm
            }
        }
        return again
    }
}

extension Preferences {
    /// What to show now. The end of the last task belongs to both choices: it is shown once, and an alarm goes before a banner.
    /// `shown`: the single tasks that the user can still see in the alarm or in the banner. The new ones join them.
    func taskNotices(_ report: TaskWatch.Report, shown: (TaskNotice) -> [FinishedTask], now: Date) -> [(how: TaskNotice, alarm: PlannedAlarm)] {
        var result: [(how: TaskNotice, alarm: PlannedAlarm)] = []
        if let all = report.all, allTasksNotice != .off {
            let isAlarm = allTasksNotice == .alarm || eachTaskNotice == .alarm && !report.finished.isEmpty
            result.append((isAlarm ? .alarm : .banner, .allDone(all.tasks, length: all.length, hasCommand: report.hasCommand, now: now)))
        } else if eachTaskNotice != .off, !report.finished.isEmpty {
            let old = shown(eachTaskNotice).filter { old in !report.finished.contains { $0.id == old.id } }
            result.append((eachTaskNotice, .finished(old + report.finished, now: now)))
        }
        if waitingNotice != .off, report.hasQuestion { result.append((waitingNotice, .waiting(report.waiting, now: now))) }
        return result
    }
}

extension FinishedTask {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Missing in what was saved before LimitBell knew Codex tasks.
        self.init(tool: (try? c.decode(TaskTool.self, forKey: .tool)) ?? .claude, id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  began: try c.decode(Date.self, forKey: .began), date: try c.decode(Date.self, forKey: .date),
                  hasFailed: (try? c.decode(Bool.self, forKey: .hasFailed)) ?? false, hasCommand: (try? c.decode(Bool.self, forKey: .hasCommand)) ?? false)
    }
}
