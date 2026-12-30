import Foundation
import Testing

/// Signs in with stand-in tools. No test opens a browser or starts a real tool. One after the other, because some of them hold the main thread.
@Suite(.serialized) @MainActor struct SignInTests {
    private let home: StandInHome
    private var log: String { home.url.path + "/log" }
    private static let good = "https://claude.com/cai/oauth/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A54545%2Fcallback&state=SECRET"
    private static let printed = "https://claude.ai/oauth/authorize?redirect_uri=https%3A%2F%2Fplatform.claude.com%2Foauth%2Fcode&state=SECRET"

    init() throws { home = try StandInHome() }

    /// `rest` is what the tool does after it has opened the browser.
    @discardableResult private func claude(_ rest: String, at path: String = ".local/bin/claude", link: String = good) throws -> String {
        try home.add(path, #"""
        [ "$1" = --version ] && { echo '2.1.0 (Claude Code)'; exit; }
        [ "$1 $2" = 'auth login' ] || exit 9
        [ "$3" = --help ] && { echo 'Usage: claude auth login [options]'; exit; }
        echo "folder ${CLAUDE_CONFIG_DIR-none}, $# words, pid $$" >> '\#(log)'
        printf "Opening browser to sign in…\nIf the browser didn't open, visit:\n\#(Self.printed.replacingOccurrences(of: "%", with: "%%"))\nPaste code here if prompted > "
        open '\#(link)'
        \#(rest)
        """#)
    }

    private func setup(_ limit: TimeInterval = 60) throws -> SignIn.Setup {
        SignIn.Setup(places: home.places, opener: try home.add("it's/opener", "echo \"opened $*\" >> '\(log)'"), limit: limit)
    }
    private var lines: [String] { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    private var pids: [pid_t] { lines.compactMap { $0.components(separatedBy: "pid ").dropFirst().first.flatMap { pid_t($0) } } }
    /// A program that has ended keeps its number for a moment, but it has no path any more.
    private func isRunning(_ pid: pid_t) -> Bool {
        var path = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &path, 4096) > 0
    }
    private var helper: String { home.url.path + "/data/sign-in" }

    /// Waits for the end, at most ten seconds.
    private func run(_ source: Provider.Source = .claudeTool, folder: URL? = nil, limit: TimeInterval = 60, onLink: @escaping (SignIn) -> Void = { _ in }) async throws -> (end: SignIn.End?, link: URL?) {
        var end: SignIn.End?, link: URL?, run: SignIn?
        run = SignIn(source, folder: folder ?? home.url.appending(path: "login"), dataDirectory: home.url.appending(path: "data"), setup: try setup(limit)) {
            link = run?.link
            run.map(onLink)
        } onEnd: { end = $0 }
        for _ in 0..<1000 where end == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(run?.link == nil)
        run?.stop()
        return (end, link)
    }

    @Test func signsIn() async throws {
        try claude("sleep 0.5")
        let result = try await run()
        #expect(result.end == .done && result.link?.absoluteString == Self.good)
        #expect(lines.first?.hasPrefix("folder \(home.url.path)/login, 2 words") == true && lines.last == "opened " + Self.good)
        #expect(!FileManager.default.fileExists(atPath: helper))
        // The usual folder has no name, because naming it would select another login.
        #expect(try await run(folder: Account(provider: .claude).folderURL).end == .done)
        #expect(lines.contains { $0.hasPrefix("folder none") })
    }

    @Test func takesTheLinkThatCodexPrints() async throws {
        let link = "https://auth.openai.com/oauth/authorize?client_id=x&redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback&state=y"
        try home.add("system/codex", #"""
        [ "$2" = --help ] && { echo 'Manage login'; echo; echo 'Usage: codex login [OPTIONS] [COMMAND]'; exit; }
        echo "$CODEX_HOME $*" >> '\#(log)'
        printf 'Starting local login server on http://localhost:1455.\nIf your browser did not open, navigate to this URL to authenticate:\n\n%s\n\n' '\#(link)' >&2
        sleep 0.5; echo 'Successfully logged in' >&2
        """#)
        let result = try await run(.codexTool)
        #expect(result.end == .done && result.link?.absoluteString == link && lines == [home.url.path + "/login login"])
    }

    @Test func tellsWhyItFailed() async throws {
        let path = try claude("echo; echo \"Login failed: access denied for me@example.com with token=abc123\"; echo \(Self.good); echo bye; exit 1")
        let command = "CLAUDE_CONFIG_DIR=\(home.url.path)/login \(path) auth login"
        #expect(try await run().end == .failed("The sign-in did not work. Claude Code says: Login failed: access denied for … with token ….", command: command))
        try claude("exit 3")
        #expect(try await run().end == .failed("The sign-in did not work. Claude Code gives no reason (code 3).", command: command))
        #expect(await (try StandInHome()).places.claude.isEmpty)
    }

    /// The tool, and the program that it has started. The second one does not end by itself.
    @Test(arguments: ["sleep 60 & echo \"pid $!\" >> LOG; wait", "trap '' TERM; (trap '' TERM; echo \"pid $(sh -c 'echo $PPID')\" >> LOG; while :; do sleep 0.2; done)"])
    func cancelLeavesNothingBehind(_ rest: String) async throws {
        try claude(rest.replacingOccurrences(of: "LOG", with: "'\(log)'"))
        var hasEnded = false
        let run = SignIn(.claudeTool, folder: home.url.appending(path: "login"), dataDirectory: home.url.appending(path: "data"), setup: try setup()) {} onEnd: { _ in hasEnded = true }
        for _ in 0..<500 where pids.count < 2 || run.link == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(run.link != nil && pids.count == 2 && pids.allSatisfy(isRunning))
        let before = lines
        run.stop()
        // At once, because LimitBell can quit now.
        #expect(!pids.contains(where: isRunning) && run.link == nil && !FileManager.default.fileExists(atPath: helper))
        try await Task.sleep(for: .milliseconds(600))
        #expect(!hasEnded && lines == before)
    }

    /// The user clicks Cancel or quits in the last moment, before LimitBell has seen the end. True if the login counts.
    @Test(arguments: [("exit 0", true), ("echo 'Login successful.'; echo ready >> LOG; sleep 60", true), ("printf 'Login successful.'; echo ready >> LOG; trap '' TERM; while :; do sleep 0.2; done", true),
                      ("exit 1", false), ("echo ready >> LOG; sleep 60", false), ("trap 'exit 0' TERM; echo ready >> LOG; while :; do sleep 0.1; done", false)])
    func aFinishedLoginCounts(_ rest: String, _ counts: Bool) async throws {
        let go = home.url.path + "/go"
        try claude("while [ ! -e '\(go)' ]; do sleep 0.02; done; " + rest.replacingOccurrences(of: "LOG", with: "'\(log)'"))
        var hasEnded = false
        let run = SignIn(.claudeTool, folder: home.url.appending(path: "login"), dataDirectory: home.url.appending(path: "data"), setup: try setup()) {} onEnd: { _ in hasEnded = true }
        for _ in 0..<500 where run.link == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(run.link != nil && !hasEnded)
        // Without a pause for the main thread, so LimitBell cannot see it before.
        try Data().write(to: URL(filePath: go))
        for _ in 0..<500 where !lines.contains("ready") && pids.contains(where: isRunning) { usleep(10_000) }
        #expect(!hasEnded && pids.count == 1)
        #expect(run.stop() == counts && !run.stop())
        #expect(!pids.contains(where: isRunning) && !FileManager.default.fileExists(atPath: helper))
        try await Task.sleep(for: .milliseconds(200))
        #expect(!hasEnded)
    }

    @Test func looksIfThereIsALogin() throws {
        let folder = home.url.appending(path: "login")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(!SignIn.hasLogin(in: folder))
        try Data(#"{"numStartups":1}"#.utf8).write(to: folder.appending(path: ".claude.json"))
        #expect(!SignIn.hasLogin(in: folder))
        try Data(#"{"numStartups":1,"oauthAccount":{}}"#.utf8).write(to: folder.appending(path: ".claude.json"))
        #expect(SignIn.hasLogin(in: folder))
        try FileManager.default.removeItem(at: folder.appending(path: ".claude.json"))
        try Data().write(to: folder.appending(path: "auth.json"))
        #expect(SignIn.hasLogin(in: folder))
    }

    @Test func hidesShortCodes() {
        for text in ["code=a1", "code: a1", #""code":"a1 b""#, "state=a1", "access_token=a1", "auth_code = 'a1'", "code%3Da1", "?code=a1&state=b2", "CODE=a1", "token a1"] {
            let reason = SignIn.reason("Login failed: \(text)") ?? ""
            #expect(reason.hasPrefix("Login failed: ") && !reason.contains("a1") && !reason.contains("b2"), "\(reason)")
        }
        #expect(SignIn.reason("Login failed: the code has expired") == "Login failed: the code has expired")
    }

    @Test func endsAfterSomeTime() async throws {
        try claude("sleep 60")
        let end = try await run(limit: 5).end
        guard case .failed(let text, let command) = end else { Issue.record("\(String(describing: end))"); return }
        #expect(text == "The sign-in took longer than 0 minutes." && command?.hasSuffix("auth login") == true)
        #expect(pids.count == 1 && !isRunning(pids[0]))
    }

    @Test func anOldToolGetsNoQuestion() async throws {
        let old = "[ \"$1\" = --version ] && { echo '1.0.5 (Claude Code)'; exit; }\n[ \"$3\" = --help ] || echo asked >> '\(log)'\necho 'Usage: claude [options] [command] [prompt]'"
        let path = try home.add(".local/bin/claude", old)
        #expect(try await run().end == .failed("Claude Code 1.0.5 (\(ToolTurns.word(path))) is too old for LimitBell. Update Claude Code.", command: "CLAUDE_CONFIG_DIR=\(home.url.path)/login \(path)"))
        // A newer one in another place does it.
        try claude("exit 0", at: "system/claude")
        #expect(try await run().end == .done && !lines.contains("asked"))
    }

    @Test func aForeignLinkIsNotTaken() async throws {
        let back = "?redirect_uri=http%3A%2F%2Flocalhost%3A1%2Fcallback"
        func takes(_ text: String, _ source: Provider.Source = .claudeTool) -> Bool { SignIn.link(in: text, source) != nil }
        #expect(takes("Visit: https://claude.ai/x\(back)") && takes("https://platform.claude.com/x\(back)") && takes("https://console.anthropic.com/x\(back)"))
        #expect(takes("https://auth.openai.com/x\(back)", .codexTool) && takes("https://chatgpt.com/x\(back)", .codexTool))
        for text in ["http://claude.ai/x\(back)", "https://claude.ai.example.com/x\(back)", "https://notclaude.ai/x\(back)", "https://claude.ai@example.com/x\(back)", "https://me@claude.ai/x\(back)",
                     "https://claude.ai:8443/x\(back)", "https://auth.openai.com/x\(back)", "https://example.com/?u=https://claude.ai/x\(back)", "https://claude.ai/x", Self.printed] {
            #expect(!takes(text), "\(text)")
        }
        #expect(!takes(Self.good, .codexTool))
        // The tool opens it as usual, but LimitBell does not offer it.
        try claude("sleep 0.3", link: "https://example.com/x" + back)
        let result = try await run()
        #expect(result.link == nil && result.end == .done)
    }

    @Test func aNewFolderIsAlwaysFree() throws {
        let work = Account(provider: .claude, folder: home.url.path + "/login")
        var p = Preferences()
        p.accounts = [work]
        #expect(p.newFolder(for: work) == home.url.path + "/login-2")
        try FileManager.default.createDirectory(at: home.url.appending(path: "login-2"), withIntermediateDirectories: true)
        p.accounts.append(Account(provider: .claude, folder: home.url.path + "/login-3"))
        #expect(p.newFolder(for: work) == home.url.path + "/login-4")
        // A link that leads nowhere has the name too.
        try FileManager.default.createSymbolicLink(atPath: home.url.path + "/login-4", withDestinationPath: home.url.path + "/nowhere")
        #expect(p.newFolder(for: work) == home.url.path + "/login-5")
        #expect(p.newFolder(for: Account(provider: .codex))?.hasPrefix("~/.codex-") == true && p.newFolder(for: Account(provider: .gemini)) == nil)
    }
}
