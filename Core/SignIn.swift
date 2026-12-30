import Foundation

/// What the user sees of a sign-in. The link itself stays in LimitBell, so the settings window does not get it.
struct SignInState: Codable, Equatable {
    var account: UUID
    /// The tool has opened the browser, and its link can be copied.
    var hasLink = false
    var isCopied = false
    /// Why it did not work. Nil while LimitBell waits for the browser.
    var problem: String?
    /// The second way: what to type in Terminal.
    var command: String?
    var isWaiting: Bool { problem == nil }
}

/// Runs the sign-in command of the provider's own tool. The tool opens the browser, waits for the answer, and keeps the login.
/// LimitBell never sees a password, a code or a token. It reads the words of the tool and the link that it opens, and saves neither.
final class SignIn {
    /// Only the tests use other values.
    struct Setup {
        var places = ToolPlaces()
        var opener = "/usr/bin/open"
        var limit: TimeInterval = 600
    }
    enum End: Equatable { case done, failed(String, command: String?) }

    /// Only in memory, for "Copy link".
    private(set) var link: URL?
    private let source: Provider.Source, provider: ToolTurns.Provider, setup: Setup, helper: URL
    private let onLink: () -> Void, onEnd: (End) -> Void
    private var tool: Process?
    /// The tool with the programs that it has started, as `kill` wants it.
    private var group: pid_t = 0
    /// What the tool says, and the link from the helper. Read on the main thread, so `stop` knows everything that has been said.
    private struct Input {
        var source: any DispatchSourceRead, descriptor: Int32, isOpen = true
        /// The start of a line that is not complete yet.
        var rest = Data()
    }
    private var inputs: [Input] = []
    private var words = ""
    private var isOver = false

    /// Starts at once. After `stop`, `onEnd` does not come any more.
    init(_ source: Provider.Source, folder: URL, dataDirectory: URL, setup: Setup = Setup(), onLink: @escaping () -> Void, onEnd: @escaping (End) -> Void) {
        (self.source, self.setup, self.onLink, self.onEnd) = (source, setup, onLink, onEnd)
        let provider = source == .claudeTool ? ToolTurns.Provider.claude(folder == TaskTool.claude.usualAccount.folderURL ? nil : folder, home: setup.places.home) : .codex(folder, setup.places)
        self.provider = provider
        helper = dataDirectory.appending(path: "sign-in")
        let places = setup.places, tools = source == .claudeTool ? places.claude : places.codex
        Task { [weak self] in
            do {
                let tool = try await ToolProcess.inBackground { try Self.tool(tools, places, provider) }
                try self?.start(tool)
            } catch {
                self?.end(.failed(error.localizedDescription, command: (error as? ReadFailure)?.command))
            }
        }
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + setup.limit) { [weak self] in
            self?.end(.failed("The sign-in took longer than \(Int(setup.limit / 60)) minutes.", command: self?.command))
        }
    }

    /// Ends the tool, also the program that a script of the tool has started. It is gone when this returns.
    /// True if the login had already worked: the tool has ended well by itself, or it has said so and was only closing.
    @discardableResult func stop() -> Bool {
        guard !isOver else { return false }
        isOver = true
        try? FileManager.default.removeItem(at: helper)
        var hasWorked = false
        if let tool {
            self.tool = nil
            let hasEnded = !Self.isRunning(tool.processIdentifier)
            // Without a group of its own, there is only the number of the tool, and after its end another program can have it.
            if group < 0 || !hasEnded {
                for signal in [SIGTERM, SIGKILL] where kill(group, signal) == 0 {
                    for _ in 0..<100 where kill(group, 0) == 0 { usleep(10_000) }
                }
            }
            for _ in 0..<50 where tool.isRunning { usleep(10_000) }
            read(0)
            hasWorked = saysItWorked || hasEnded && !tool.isRunning && tool.terminationReason == .exit && tool.terminationStatus == 0
        }
        for input in inputs where input.isOpen { input.source.cancel() }
        (link, words, inputs) = (nil, "", [])
        return hasWorked
    }

    private func end(_ end: End) {
        guard !isOver else { return }
        onEnd(stop() ? .done : end)
    }

    /// Also false for a program that has ended, but that the system still remembers.
    private static func isRunning(_ pid: pid_t) -> Bool {
        var path = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &path, 4096) > 0
    }

    /// The words of both tools after they have saved the login. They can need a moment to close then.
    private var saysItWorked: Bool {
        let all = words + String(decoding: inputs.first?.rest ?? Data(), as: UTF8.self)
        return ["login successful", "successfully logged in"].contains { all.localizedCaseInsensitiveContains($0) }
    }

    /// If a tool has saved a login in this new folder, or has begun to. It only looks if there is one, and does not read it.
    static func hasLogin(in folder: URL) -> Bool {
        let fm = FileManager.default
        if ["auth.json", ".credentials.json"].contains(where: { fm.fileExists(atPath: folder.appending(path: $0).path) }) { return true }
        return ClaudeReader.notesAccount(in: folder)
    }

    private var command: String? { tool?.executableURL.map { provider.command($0) } }

    /// The first tool that knows the command. An older one would take the words of the command as a question to the model.
    private nonisolated static func tool(_ tools: [URL], _ places: ToolPlaces, _ provider: ToolTurns.Provider) throws -> URL {
        try ToolTurns.shared.ask(tools, places, folder: "sign-in", provider: provider, total: 30) { tool, timeout in
            let process = try ToolProcess(tool: tool, arguments: provider.arguments + ["--help"], environment: provider.environment, directory: URL(filePath: "/"),
                                          timeout: timeout, places: places)
            defer { process.finish() }
            var buffer = Data()
            let usage = try process.line(&buffer) { String(decoding: $0, as: UTF8.self).localizedCaseInsensitiveContains("usage") }
            guard String(decoding: usage, as: UTF8.self).contains(" login") else { throw ToolFailure.tooOld }
            return tool
        }
    }

    private func start(_ file: URL) throws {
        guard !isOver else { return }
        let fm = FileManager.default, pipe = Pipe(), tool = Process(), path = helper.appending(path: "link").path, opener = helper.appending(path: "open")
        try? fm.removeItem(at: helper)
        try fm.createDirectory(at: helper, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Claude Code prints another link than the one it opens. The printed one ends with a code for Terminal, so it is of no use here.
        try Data(#"""
        #!/bin/zsh -f
        # LimitBell puts this in front of the PATH during a sign-in. It tells LimitBell the link that the tool opens, and then opens it as usual.
        { zmodload zsh/system && sysopen -w -o nonblock -u link ${0:h}/link && print -r -u $link -- $1 } 2>/dev/null
        exec \#(setup.opener.shellQuoted) "$@"
        """#.utf8).write(to: opener)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: opener.path)
        // The link goes through a pipe with a name, so it is never in a file.
        guard mkfifo(path, 0o600) == 0 else { throw CocoaError(.fileWriteUnknown) }
        let links = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        guard links >= 0 else { throw CocoaError(.fileReadUnknown) }

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = helper.path + ":" + setup.places.path(for: file)
        for (key, value) in provider.environment { environment[key] = value }
        (tool.executableURL, tool.arguments, tool.environment, tool.currentDirectoryURL) = (file, provider.arguments, environment, helper)
        (tool.standardInput, tool.standardOutput, tool.standardError) = (FileHandle.nullDevice, pipe, pipe)
        tool.terminationHandler = { [weak self] tool in
            let code = tool.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(code) } }
        }
        let handles = [pipe.fileHandleForReading, FileHandle(fileDescriptor: links, closeOnDealloc: true)]
        try tool.run()
        self.tool = tool
        group = getpgid(tool.processIdentifier) == tool.processIdentifier ? -tool.processIdentifier : tool.processIdentifier
        for (i, handle) in handles.enumerated() {
            let descriptor = handle.fileDescriptor, source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
            _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read(i) } }
            source.setCancelHandler { try? handle.close() }
            inputs.append(Input(source: source, descriptor: descriptor))
            source.resume()
        }
    }

    /// Everything that is there now. It does not wait.
    private func read(_ i: Int) {
        guard inputs.indices.contains(i), inputs[i].isOpen else { return }
        var buffer = [UInt8](repeating: 0, count: 8192)
        for _ in 0..<100 {
            let count = Darwin.read(inputs[i].descriptor, &buffer, buffer.count)
            if count == 0 {
                inputs[i].isOpen = false
                inputs[i].source.cancel()
            }
            guard count > 0 else { return }
            take(Data(buffer[..<count]), i)
        }
    }

    private func take(_ data: Data, _ i: Int) {
        inputs[i].rest.append(data)
        while let end = inputs[i].rest.firstIndex(of: 0x0A) {
            let line = String(decoding: inputs[i].rest[..<end], as: UTF8.self)
            inputs[i].rest = Data(inputs[i].rest[(end + 1)...])
            if !isOver, link == nil, let new = Self.link(in: line, source) {
                link = new
                onLink()
                // The user of the link can have ended the sign-in.
                guard inputs.indices.contains(i) else { return }
            } else if !line.contains("://") {
                words = String((words + line + "\n").suffix(4000))
            }
        }
        if inputs[i].rest.count > 20_000 { inputs[i].rest = Data() }
    }

    private func ended(_ code: Int32) {
        guard !isOver else { return }
        // The last words.
        read(0)
        if code == 0 { return end(.done) }
        let reason = Self.reason(words + String(decoding: inputs.first?.rest ?? Data(), as: UTF8.self))
        end(.failed("The sign-in did not work. \(reason.map { "\(provider.name) says: \($0)." } ?? "\(provider.name) gives no reason (code \(code)).")", command: command))
    }

    /// The last line that sounds like a problem, without anything that looks like a secret.
    static func reason(_ words: String) -> String? {
        let signs = ["error", "fail", "denied", "expired", "refused", "unable", "timed out", "in use", "not "]
        let line = words.components(separatedBy: .newlines).last { line in !line.contains("://") && signs.contains { line.localizedCaseInsensitiveContains($0) } }
        // Here also short values, because the codes of a sign-in can be short.
        let secret = #"(?i)([\w-]*(?:code|state|token)[\w-]*)["']?\s*(?:[:=]|%3[AD])\s*(?:"[^"]*"|'[^']*'|\S+)"#
        return line.map { ToolProcess.short($0.replacingOccurrences(of: secret, with: "$1 …", options: .regularExpression)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Only a link to the provider, and only one that brings the browser back to the tool on this Mac. LimitBell does not ask for codes.
    static func link(in line: String, _ source: Provider.Source) -> URL? {
        guard let range = line.range(of: #"https://[^\s"'<>\x1B]+"#, options: .regularExpression), let link = URLComponents(string: String(line[range])),
              let host = link.host?.lowercased(), link.user == nil, link.password == nil, link.port == nil else { return nil }
        let hosts = source == .claudeTool ? ["claude.ai", "claude.com", "anthropic.com"] : ["openai.com", "chatgpt.com"]
        guard hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        let back = link.queryItems?.first { $0.name == "redirect_uri" }?.value.flatMap { URLComponents(string: $0) }?.host
        return back == "localhost" || back == "127.0.0.1" ? link.url : nil
    }
}

extension Provider {
    /// What the user has to know before a sign-in.
    var signInNote: String? { self == .claude ? "This needs a paid Claude plan. A free account cannot sign in here." : nil }
}

extension Preferences {
    /// "~/.claude-2" for an account that would share "~/.claude", or the next number that is free. Never a name that is already there, also not a link that leads nowhere.
    func newFolder(for account: Account) -> String? {
        guard let usual = account.folder ?? account.provider.defaultFolder else { return nil }
        let used = accounts.compactMap(\.folderURL?.path)
        return (2...99).map { "\(usual)-\($0)" }.first {
            let path = ($0 as NSString).expandingTildeInPath
            return !used.contains(path) && (try? FileManager.default.attributesOfItem(atPath: path)) == nil
        }
    }
}
