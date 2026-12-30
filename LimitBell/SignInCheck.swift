#if DEBUG
import AppKit

/// Signs in with a stand-in for Claude Code, in a whole app: from the button on the card to the numbers. No browser opens, and no real tool runs.
/// Like the other pictures, with its own preferences, folders and clipboard.
extension Snapshots {
    static func signIn(to folder: URL) -> String {
        let name = root.appending(path: "sign-in").path, defaults = UserDefaults(suiteName: name)!
        let home = root.appending(path: "sign-in-home"), tool = home.appending(path: ".local/bin/claude"), login = home.appending(path: "login"), second = home.appending(path: "login-2")
        let chosen: String? = login.path
        let fm = FileManager.default, link = "https://claude.com/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A1%2Fcallback"
        for folder in [tool.deletingLastPathComponent(), login] { try? fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        // The file "browser" says what the user does in the browser. The file "account" is the login.
        try? Data(#"""
        #!/bin/sh
        me=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/account
        case "$1 $3" in
        "--version "*) echo '2.1.353 (Claude Code)';;
        "auth --help") echo 'Usage: claude auth login [options]';;
        "auth "*) echo $$ > '\#(home.path)/pid'; open '\#(link)'
            while [ ! -s '\#(home.path)/browser' ]; do sleep 0.05; done
            read who < '\#(home.path)/browser'; rm '\#(home.path)/browser'
            [ "$who" = no ] && { echo 'Login failed: access denied'; exit 1; }
            [ "$who" = free ] && { echo '{"oauthAccount":{}}' > "${me%/*}/.claude.json"; echo 'Login failed: no access'; exit 1; }
            [ "$who" = saving ] && { echo '{"oauthAccount":{}}' > "${me%/*}/.claude.json"; touch '\#(home.path)/ready'; sleep 60; }
            echo ${who#closing} > "$me"
            case $who in closing*) echo 'Login successful.'; touch '\#(home.path)/ready'; sleep 60;; esac;;
        *)  read a; echo '{"type":"control_response","response":{"request_id":"1"}}'; read b
            used=null; [ -s "$me" ] && used="{\"five_hour\":{\"utilization\":$(cat "$me")}}"
            plan=null; [ -s "$me" ] && plan='"max"'
            echo "{\"type\":\"control_response\",\"response\":{\"request_id\":\"2\",\"response\":{\"subscription_type\":$plan,\"rate_limits\":$used}}}";;
        esac
        """#.utf8).write(to: tool)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        var preferences = Preferences(), steps: [String] = []
        preferences.accounts = [Account(provider: .claude, name: "Work", folder: chosen)]
        defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences")
        let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "sign-in-data"))
        store.notifications.isSchedulingEnabled = false
        store.signInSetup = SignIn.Setup(places: ToolPlaces(home: home.path, system: [], apps: []), opener: "/usr/bin/true")
        store.pasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        func expect(_ name: String, _ isRight: Bool, _ detail: String = "") { steps.append("\(name) " + (isRight ? "ok" : "WRONG \(detail)")) }
        func wait(_ isDone: () -> Bool) -> Bool {
            let end = Date(timeIntervalSinceNow: 10)
            while !isDone(), Date() < end { RunLoop.main.run(until: .now + 0.02) }
            return isDone()
        }
        func shows(_ picture: String, settings isSettings: Bool = false, _ words: String...) -> Bool {
            let file = folder.appending(path: "\(picture).png")
            if isSettings { settings(store, "accounts-all", file) } else { capture(PanelView(store), file) }
            let text = InputCheck.readText(in: file).replacingOccurrences(of: "\n", with: " ")
            return words.allSatisfy(text.contains)
        }
        func browser(_ answer: String) { try? Data((answer + "\n").utf8).write(to: home.appending(path: "browser")) }
        func used(_ i: Int) -> Double? { store.usage[store.preferences.accounts[i].id]?.fiveHour?.usedPercentage }
        var isToolRunning: Bool {
            guard let pid = (try? String(contentsOf: home.appending(path: "pid"), encoding: .utf8)).flatMap({ pid_t($0.trimmingCharacters(in: .newlines)) }) else { return false }
            return kill(pid, 0) == 0
        }
        var isAlive: Bool {
            guard let pid = (try? String(contentsOf: home.appending(path: "pid"), encoding: .utf8)).flatMap({ pid_t($0.trimmingCharacters(in: .newlines)) }) else { return false }
            var path = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(pid, &path, 4096) > 0
        }
        func starts(_ i: Int, replaces: Bool = false) -> Bool {
            store.signIn(store.preferences.accounts[i], replaces: replaces)
            return wait { store.signIn?.hasLink == true } && isToolRunning
        }
        var work: Account { store.preferences.accounts[0] }

        store.refresh()
        expect("signed out", wait { store.signedOut[work.id] != nil } && shows("sign-in-card", "is not signed in with a Claude plan", "needs a paid Claude plan", "Sign in", "Plan has no limits") && shows("sign-in-settings", settings: true, "Sign in", "needs a paid Claude plan", "Plan has no limits", "Or type this in Terminal"))
        expect("waits", starts(0) && shows("sign-in-waiting", "Finish the sign-in in your browser", "needs a paid Claude plan", "Copy link", "Cancel", "Plan has no limits") && shows("sign-in-waiting-settings", settings: true, "Finish the sign-in", "needs a paid Claude plan", "Copy link", "Plan has no limits"))
        store.copySignInLink()
        expect("copies the link", store.pasteboard.string(forType: .string) == link && store.signIn?.isCopied == true)
        browser("no")
        expect("failed", wait { store.signIn?.isWaiting == false } && shows("sign-in-failed", "access denied", "open Terminal", "needs a paid Claude plan", "Sign in", "Plan has no limits"))
        expect("signed in, and asks at once", starts(0) && { browser("24"); return wait { used(0) == 24 } }() && store.signIn == nil && store.signedOut.isEmpty && store.problems.isEmpty && !isToolRunning)

        // A second account. It first shares the folder of the first one.
        store.addAccount(.claude)
        store.change(store.preferences.accounts[1]) { ($0.name, $0.folder) = ("Private", chosen) }
        expect("second account", shows("sign-in-second", "has no login of its own yet", "Sign in with the other") && shows("sign-in-second-settings", settings: true, "already uses this login", "Or type this in Terminal"))
        expect("only one at a time", starts(1) && { store.signIn(work, replaces: true); return store.signIn?.account == store.preferences.accounts[1].id }() && fm.fileExists(atPath: second.path))
        store.cancelSignIn()
        expect("cancel leaves nothing", store.signIn == nil && !isToolRunning && !fm.fileExists(atPath: second.path) && store.preferences.accounts[1].folder == chosen)
        expect("quitting leaves nothing", starts(1) && { store.endSignIn(); return !isToolRunning && !fm.fileExists(atPath: second.path) }())
        store.cancelSignIn()
        store.take(SettingsChange(kind: .signIn, account: store.preferences.accounts[1].id))
        expect("a folder of its own", wait { store.signIn?.hasLink == true } && { browser("61"); return wait { used(1) == 61 } }() && used(0) == 24 && store.preferences.accounts[1].folderURL?.path == second.standardizedFileURL.path, store.preferences.accounts[1].folder ?? "nil")

        // The user is faster than LimitBell sees the end. Nothing here gives the main thread a pause, so LimitBell cannot see it.
        let ready = home.appending(path: "ready")
        func inTheLastMoment(_ answer: String, _ action: () -> Void) -> Bool {
            store.change(store.preferences.accounts[1]) { $0.folder = chosen }
            try? fm.removeItem(at: second)
            try? fm.removeItem(at: ready)
            guard starts(1) else { return false }
            browser(answer)
            for _ in 0..<500 where isAlive && !fm.fileExists(atPath: ready.path) { usleep(10_000) }
            guard store.signIn?.isWaiting == true else { return false }
            action()
            return !isToolRunning && fm.fileExists(atPath: second.path)
        }
        /// Also as LimitBell finds it after the next start.
        func isKept() -> Bool {
            let saved = defaults.data(forKey: "preferences").flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
            return saved?.accounts[1].folderURL?.path == second.standardizedFileURL.path && store.preferences.accounts == saved?.accounts
        }
        for (when, answer) in [("after the end", "62"), ("while closing", "closing62")] {
            expect("cancel \(when)", inTheLastMoment(answer) { store.cancelSignIn() } && isKept() && store.signIn == nil && wait { used(1) == 62 } && used(0) == 24)
            expect("quit \(when)", inTheLastMoment(answer) { store.endSignIn() } && isKept())
            let old = store.preferences
            expect("remove \(when)", inTheLastMoment(answer) { store.removeAccount(store.preferences.accounts[1]) } && store.preferences.accounts == [work] && store.signIn == nil)
            store.preferences = old
        }
        expect("cancel while saving", inTheLastMoment("saving") { store.cancelSignIn() } && isKept())
        store.change(store.preferences.accounts[1]) { $0.folder = second.path }
        try? Data("61".utf8).write(to: second.appending(path: "account"))
        store.clearUsage(store.preferences.accounts[1])
        store.refresh()
        expect("asks again", wait { used(1) == 61 })

        // Another account in the same folder. This page has the question behind the button.
        store.selectedAccount = work.id
        expect("offers another account only in Settings", shows("sign-in-another-settings", settings: true, "Sign in with another account") && !shows("sign-in-done", "Sign in"))
        store.signIn(work)
        expect("replaces only after a question", store.signIn == nil)
        expect("replaces", starts(0, replaces: true) && { browser("5"); return wait { store.signIn == nil } }() && store.usage[work.id] == nil && wait { used(0) == 5 } && used(1) == 61)
        expect("removing the account ends it", starts(1, replaces: true) && { store.removeAccount(store.preferences.accounts[1]); return store.signIn == nil && !isToolRunning }() && fm.fileExists(atPath: second.path))

        // A free account: Claude Code notes it, but does not sign it in. The user then says so, on the card or in Settings.
        store.addAccount(.claude)
        store.change(store.preferences.accounts[1]) { ($0.name, $0.folder) = ("Free", chosen) }
        var free: Account { store.preferences.accounts[1] }
        func press(_ title: String) {
            let host = Host(width: Panel.width) { PanelView(store).content }
            host.render()
            func find(_ view: NSView) -> [Press] { (view as? Press).map { [$0] } ?? view.subviews.flatMap(find) }
            find(host).last { $0.look.title == title }?.press()
            host.end()
        }
        func isEnded() -> Bool { free.limits == .noLimits && store.signIn == nil && !isToolRunning }
        func again() -> Bool { store.change(free) { $0.limits = nil }; return wait { store.signedOut[free.id] != nil } }
        expect("free account", starts(1) && { browser("free"); return wait { store.signIn == nil && store.signedOut[free.id] != nil } }() && free.folder != chosen
            && shows("sign-in-free", "probably has no paid plan", "needs a paid Claude plan", "Plan has no limits") && shows("sign-in-free-settings", settings: true, "probably has no paid plan", "Plan has no limits"))
        let folder3 = free.folder
        expect("no limits while waiting", starts(1) && shows("sign-in-free-waiting", "Finish the sign-in", "Plan has no limits") && { press("Plan has no limits"); return isEnded() }() && free.folder == folder3
            && shows("sign-in-no-limits", "No limits on this plan"))
        expect("no limits in Settings", again() && starts(1) && {
            var new = store.preferences
            new.accounts[1].limits = .noLimits
            store.take(SettingsChange(kind: .preferences, preferences: new))
            return isEnded()
        }())
        expect("no limits after a failure", again() && starts(1) && { browser("no"); return wait { store.signIn?.isWaiting == false } }() && { press("Plan has no limits"); return isEnded() }())
        expect("the first account stays", used(0) == 5 && work.limits == nil)
        store.areToolsEnabled = false
        store.preferences.accounts = [Account(provider: .codex)]
        store.setSampleProblem("Codex is not signed in with a ChatGPT account.", work.id, signIn: "codex login")
        expect("Codex as before", shows("sign-in-codex", "ChatGPT account", "Sign in") && !shows("sign-in-codex", "paid") && !shows("sign-in-codex", "no limits"))
        store.pasteboard.releaseGlobally()
        defaults.removePersistentDomain(forName: name)
        return "sign-in: " + steps.joined(separator: ", ")
    }
}
#endif
