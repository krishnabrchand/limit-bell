#if DEBUG
import AppKit

/// Draws the settings and the alarms for the tasks of Claude Code and Codex, and checks them in a whole app: from the files of the hook to the window and the panel.
/// Like the other pictures, with sample data and with its own preferences and folders. The hook itself does not run here.
extension Snapshots {
    static func tasks(to folder: URL) -> String {
        let name = root.appending(path: "tasks").path
        let defaults = UserDefaults(suiteName: name)!
        let login = root.appending(path: "tasks-login"), file = ToolSettingsFile(folder: login)
        try? FileManager.default.createDirectory(at: login, withIntermediateDirectories: true)
        var steps: [String] = []
        func expect(_ name: String, _ isRight: Bool, _ detail: String = "") { steps.append("\(name) " + (isRight ? "ok" : "WRONG \(detail)")) }
        func start() -> AppStore {
            let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "tasks-data"))
            store.notifications.isSchedulingEnabled = false
            store.areToolsEnabled = false
            store.refreshBridgeStatus()
            store.refresh()
            return store
        }
        /// The user sees the picture, so this reads the words in it.
        func reads(_ picture: String, _ words: [String]) -> Bool {
            let text = InputCheck.readText(in: folder.appending(path: "\(picture).png"))
            return words.allSatisfy(text.contains)
        }
        func shows(_ panel: PanelView, _ picture: String, _ words: String...) -> Bool {
            capture(panel, folder.appending(path: "\(picture).png"))
            return reads(picture, words)
        }
        func settingsShow(_ store: AppStore, _ picture: String, _ words: String...) -> Bool {
            settings(store, "tasks", folder.appending(path: "\(picture).png"))
            return reads(picture, words)
        }

        var preferences = Preferences()
        preferences.accounts[0].folder = login.path
        let codexLogin = root.appending(path: "tasks-codex"), codexFile = ToolSettingsFile(tool: .codex, folder: codexLogin)
        try? FileManager.default.createDirectory(at: codexLogin, withIntermediateDirectories: true)
        try? Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8).write(to: codexFile.url)
        preferences.accounts.append(Account(provider: .codex, folder: codexLogin.path))
        preferences.ringUntilStopped = true
        defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences")
        let store = start(), hooks = store.taskHooks[1], codex = store.taskHooks[3]
        // The usual folders are real, so nothing here may connect them.
        guard store.taskHooks.map(\.isUsual) == [true, false, true, false] else { return "tasks: WRONG, the usual folders are not the first ones" }

        try? Data("{ broken".utf8).write(to: file.url)
        store.setTasksConnected(true, hooks)
        expect("a broken file stays", settingsShow(store, "tasks-broken", "not valid JSON") && (try? String(contentsOf: file.url, encoding: .utf8)) == "{ broken")
        try? Data(#"{"model":"opus"}"#.utf8).write(to: file.url)
        store.refreshBridgeStatus()
        expect("no line before Connect", store.connectedTools.isEmpty && !shows(PanelView(store), "tasks-none", "Claude tasks running"))
        store.setTasksConnected(true, hooks)
        expect("connected", settingsShow(store, "settings-tasks", "Disconnect", "When each task finishes", "Banner", "you also have to allow", "by the Claude app with any account", "by the ChatGPT app with any account"))

        /// As the hook writes it. Process 1 always runs.
        func write(_ project: String, _ kind: String, _ event: String, ago: Double, _ tasks: String = "") {
            try? Data("\(Date().timeIntervalSince1970 - ago) \(event) 1 \(project)\n\(tasks)".utf8).write(to: hooks.eventsURL.appending(path: "\(project).\(kind)"))
        }
        func titles(_ store: AppStore) -> [String] { store.refresh(); InputCheck.wait(); return store.ringing.map(\.title) }
        func bannerShows(_ picture: String, _ words: String...) -> Bool {
            guard let view = store.banner.panel?.contentView else { return false }
            CheckTools.save(view, folder.appending(path: "\(picture).png"))
            let text = InputCheck.readText(in: folder.appending(path: "\(picture).png")).replacingOccurrences(of: "\n", with: " ")
            return words.allSatisfy(text.contains)
        }
        let done = "All Claude tasks are done", waiting = "Claude is waiting for your answer"
        for (project, ago) in [("website", 300.0), ("api", 290), ("docs", 280), ("shop", 200)] { write(project, "start", "UserPromptSubmit", ago: ago) }
        expect("nothing rings while they work", titles(store) == [])
        expect("the line in the panel", shows(PanelView(store), "tasks-panel", "4 Claude tasks running"))
        write("shop", "wait", "Notification", ago: 20)
        expect("questions are off", titles(store) == [] && store.banner.panel == nil)
        store.preferences.waitingNotice = .alarm
        write("shop", "wait", "Notification", ago: 1)
        // Only a question after the last one that was seen.
        expect("a question rings", titles(store) == [waiting] && shows(PanelView(store), "tasks-waiting", "for your"))

        // One is done while an alarm rings. Its banner is silent, below the alarm window, and takes no keyboard focus.
        store.preferences.eachTaskNotice = .banner
        let key = NSApp.keyWindow, isActive = NSApp.isActive
        write("website", "stop", "Stop", ago: 60)
        expect("a banner for one task", titles(store) == [waiting] && bannerShows("tasks-banner", "Claude finished: website", "Worked for 4m."))
        let banner = store.banner.panel?.frame ?? .zero, area = NSScreen.main?.visibleFrame ?? .zero
        expect("below the alarm window", store.alarmWindow.frame.map { !$0.intersects(banner) && banner.maxY < $0.minY } == true && area.contains(banner))
        expect("no keyboard focus", store.banner.panel?.canBecomeKey == false && NSApp.keyWindow === key && NSApp.isActive == isActive)
        write("api", "stop", "StopFailure", ago: 30)
        write("docs", "stop", "Stop", ago: 20)
        expect("several are one banner", titles(store) == [waiting] && bannerShows("tasks-banner-three", "3 Claude tasks finished", "website, api, docs.", "1 stopped with an error"))
        store.banner.pointer = { NSPoint(x: banner.midX, y: store.banner.panel?.frame.midY ?? 0) }
        RunLoop.main.run(until: .now + 6.6)
        expect("stays under the pointer", store.banner.panel != nil)
        store.banner.pointer = { .zero }
        RunLoop.main.run(until: .now + 1.5)
        expect("then goes by itself", store.banner.panel == nil)
        expect("the finished tasks in the panel", shows(PanelView(store), "tasks-finished", "1 Claude task running", "website", "docs"))

        store.preferences.waitingNotice = .off
        expect("no question alarm after it is switched off", titles(store) == [])
        write("shop", "stop", "Stop", ago: 10, "shell\trunning\n")
        expect("all done, once", titles(store) == [done] && store.ringing[0].body.hasPrefix("4 tasks, ") && store.ringing[0].body.hasSuffix("m. 1 stopped with an error. A background command still runs.") && store.banner.panel == nil, store.ringing.first?.body ?? "nil")
        if let window = store.alarmWindow.contentView { CheckTools.save(window, folder.appending(path: "tasks-window.png")) }
        expect("the window", InputCheck.readText(in: folder.appending(path: "tasks-window.png")).contains(done))
        expect("in the panel", shows(PanelView(store), "tasks-ringing", "are done", "No Claude tasks running"))
        let restarted = start()
        expect("after a restart", titles(restarted) == [done] && restarted.finishedTasks.map(\.name) == ["shop", "docs", "api", "website"])
        restarted.stop(restarted.ringing[0])
        store.snooze(store.ringing[0])
        expect("snoozed", titles(store) == [] && store.snoozed.map(\.title) == [done])
        write("shop", "start", "UserPromptSubmit", ago: 9)
        expect("new work removes it", titles(store) == [] && store.snoozed.isEmpty && store.runningTasks == [.claude: 1])
        write("shop", "stop", "Stop", ago: 8)
        expect("and the end rings again", titles(store) == [done])
        store.stop(store.ringing[0])

        // A click closes the banner. If macOS permits notifications, a silent one comes instead of it.
        store.preferences.allTasksNotice = .banner
        store.preferences.taskMinutes = 0
        func work(_ project: String) {
            write(project, "start", "UserPromptSubmit", ago: 0.2)
            store.refresh()
            write(project, "stop", "Stop", ago: 0)
            RunLoop.main.run(until: .now + TaskWatch.pause + 0.1)
        }
        work("docs")
        expect("a banner for all", titles(store) == [] && bannerShows("tasks-banner-all", done, "1 task"))
        if let panel = store.banner.panel { InputCheck.click(NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2), in: panel) }
        InputCheck.wait()
        expect("a click closes it", store.banner.panel == nil)
        store.notifications.actAsAuthorized()
        work("api")
        expect("a notification of macOS", titles(store) == [] && store.notifications.delivered.last?.id == "banner.tasks.done" && store.notifications.delivered.count == 1 && store.banner.panel == nil)

        // Codex too. The user first has to allow its hooks, so nothing arrives at first.
        store.setTasksConnected(true, codex)
        expect("Codex waits for the first task", settingsShow(store, "settings-tasks-codex", "Waiting for the first task", "One more step") && store.connectedTools == [.claude, .codex])
        func writeCodex(_ project: String, _ kind: String, _ event: String, ago: Double, agent: String = "") {
            try? Data("\(Date().timeIntervalSince1970 - ago) \(event) 1 \(project)\n".utf8).write(to: codex.eventsURL.appending(path: "x-\(project)\(agent).\(kind)"))
        }
        store.preferences.allTasksNotice = .alarm
        store.preferences.eachTaskNotice = .off
        write("website", "start", "UserPromptSubmit", ago: 0.2)
        writeCodex("shop", "start", "UserPromptSubmit", ago: 0.2)
        writeCodex("shop", "start", "UserPromptSubmit", ago: 0.1, agent: "~agent")
        writeCodex("shop", "stop", "Stop", ago: 0)
        expect("both in the panel", titles(store) == [] && shows(PanelView(store), "tasks-both", "1 Claude task, 1 Codex task running"))
        expect("Codex is connected", store.hasSeenCodexTask && start().hasSeenCodexTask && !settingsShow(store, "settings-tasks-both", "Waiting for"))
        write("website", "stop", "Stop", ago: 0)
        RunLoop.main.run(until: .now + TaskWatch.pause + 0.1)
        expect("the agent of Codex still works", titles(store) == [])
        writeCodex("shop", "stop", "SubagentStop", ago: 0, agent: "~agent")
        RunLoop.main.run(until: .now + TaskWatch.pause + 0.1)
        expect("all of both", titles(store) == ["All tasks are done"] && store.ringing[0].body.hasPrefix("2 tasks, "), titles(store).joined())
        let long = "A very long name that does not fit into one row of the settings, not even in a wide window"
        store.preferences.accounts[0].name = "Work"
        store.preferences.accounts[1].name = long
        store.preferences.accounts.append(Account(provider: .claude, name: "Private"))
        expect("the names of the accounts", settingsShow(store, "settings-tasks-names", "Private", "Work", "A very long name") && !reads("settings-tasks-names", ["wide window"]))
        store.setTasksConnected(false, codex)
        expect("Disconnect Codex", store.connectedTools == [.claude] && codexFile.hasOnlyOneHook)
        store.setTasksConnected(false, hooks)
        expect("Disconnect", titles(store) == [] && store.finishedTasks == [] && (try? file.read())?.keys.sorted() == ["model"])
        defaults.removePersistentDomain(forName: name)
        return "tasks: " + steps.joined(separator: ", ")
    }
}

private extension ToolSettingsFile {
    var hasOnlyOneHook: Bool {
        let hooks = (try? read())?["hooks"] as? [String: [[String: Any]]]
        return hooks?.count == 1 && hooks?["Stop"]?.count == 1
    }
}
#endif
