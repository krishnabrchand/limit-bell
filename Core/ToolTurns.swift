import Foundation

/// Asks the tools of one provider one after the other, until one has the limits. An old or broken one must not hide a good one.
nonisolated final class ToolTurns: @unchecked Sendable {
    static let shared = ToolTurns()

    /// What the user reads about a tool.
    struct Provider: Sendable {
        /// "Codex" or "Claude Code".
        var name: String
        /// The message if there is no tool.
        var missing: String
        /// What to install if there is no Node.js.
        var instead: String
        /// The kind of account.
        var account: String
        /// What else can be wrong if nobody is signed in, with a space before it. Only looked up for that message.
        var hint: @Sendable () -> String = { "" }
        /// Chooses the login folder. Nil removes a variable.
        var environment: [String: String?] = [:]
        /// The command that signs in.
        var arguments: [String] = []
        /// The same choice of the folder for Terminal, with a space at the end. Empty for the usual folder.
        var prefix = ""

        /// What to type in Terminal to sign in. An old tool does not know the command, but it asks for the sign-in when it starts.
        func command(_ tool: URL, isOld: Bool = false) -> String { prefix + ([ToolTurns.word(tool.path)] + (isOld ? [] : arguments)).joined(separator: " ") }

        /// `configDirectory` is nil for the usual login. Naming the usual folder would select another login.
        static func claude(_ configDirectory: URL?, home: String = NSHomeDirectory()) -> Provider {
            Provider(name: "Claude Code", missing: "Claude Code was not found on this Mac. Install it and sign in, or set the times yourself.",
                     instead: "install Claude Code with its own installer", account: "Claude plan", hint: {
                         ClaudeReader.notesAccount(in: configDirectory ?? URL(filePath: home))
                             ? " The account from the last sign-in probably has no paid plan. If it has one, its login may have expired. Then sign in again."
                             : " The Claude app has its own sign-in, which does not count here."
                     },
                     environment: ["CLAUDE_CONFIG_DIR": configDirectory?.path, "DISABLE_AUTOUPDATER": "1"], arguments: ["auth", "login"],
                     prefix: configDirectory.map { "CLAUDE_CONFIG_DIR=\(ToolTurns.word($0.path)) " } ?? "")
        }

        static func codex(_ home: URL, _ places: ToolPlaces) -> Provider {
            Provider(name: "Codex", missing: "Codex was not found on this Mac. Install Codex or the ChatGPT app, or set the times yourself.",
                     instead: "install the ChatGPT app, which has Codex inside", account: "ChatGPT account",
                     environment: ["CODEX_HOME": home.path], arguments: ["login"], prefix: home.path == places.usualCodexHome ? "" : "CODEX_HOME=\(ToolTurns.word(home.path)) ")
        }
    }

    /// An update of the tool gives another key.
    private struct Key: Hashable { var file: String; var modified: Date?; var folder: String }
    private struct Note { var failure: ToolFailure?; var hasWorked = false; var date = Date() }
    private let lock = NSLock()
    /// Since the start of LimitBell.
    private var notes: [Key: Note] = [:]
    private var versions: [Key: String] = [:]

    /// `folder` is the login folder, because a tool can work with one and not with another. `total` is the longest time for all tools together.
    func ask<Answer>(_ tools: [URL], _ places: ToolPlaces, folder: String, provider: Provider, total: TimeInterval, read: (URL, TimeInterval) throws -> Answer) throws -> Answer {
        let end = ProcessInfo.processInfo.systemUptime + total
        let known = tools.map { tool in
            let key = key(tool, folder)
            return (tool: tool, key: key, note: lock.withLock { notes[key] })
        }
        // The one that worked comes first, and the ones that cost the most time come last.
        let turns = known.enumerated().sorted { (Self.order($0.element.note), $0.offset) < (Self.order($1.element.note), $1.offset) }.map(\.element)
        // The failure that tells the user most.
        var clearest: (tool: URL, key: Key, failure: ToolFailure)?
        for (i, turn) in turns.enumerated() {
            let left = end - ProcessInfo.processInfo.systemUptime
            guard left > 1 || i == 0 else { break }
            // There is a clear answer already, so a silent tool costs time only now and then.
            if clearest?.failure.isAnswer == true, let note = turn.note, note.failure?.isSilent == true, note.date.timeIntervalSinceNow > -600 { continue }
            let most = i == turns.count - 1 ? left : min(left, total * (turn.note?.hasWorked == true ? 2 : 1) / 3)
            do {
                let answer = try read(turn.tool, most)
                lock.withLock { notes[turn.key] = Note(hasWorked: true) }
                return answer
            } catch let failure as ToolFailure {
                lock.withLock { notes[turn.key] = Note(failure: failure, hasWorked: turn.note?.hasWorked == true) }
                if failure.rank > clearest?.failure.rank ?? -1 { clearest = (turn.tool, turn.key, failure) }
            }
        }
        guard let clearest else { throw ReadFailure(errorDescription: provider.missing) }
        let version = clearest.failure == .needsNode ? nil : version(clearest.tool, clearest.key, places)
        let isSignedOut = clearest.failure == .signedOut, isOld = clearest.failure == .tooOld
        throw ReadFailure(errorDescription: Self.text(clearest.failure, clearest.tool, version: version, provider), isSignedOut: isSignedOut,
                          command: isSignedOut || isOld ? provider.command(clearest.tool, isOld: isOld) : nil)
    }

    private static func order(_ note: Note?) -> Int {
        guard let note else { return 1 }
        guard let failure = note.failure else { return 0 }
        return note.hasWorked ? 2 : failure.isSilent ? 4 : 3
    }

    private func key(_ tool: URL, _ folder: String) -> Key {
        let file = tool.resolvingSymlinksInPath()
        return Key(file: file.path, modified: (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, folder: folder)
    }

    /// Only for the message about a problem. Empty if the tool does not tell.
    private func version(_ tool: URL, _ key: Key, _ places: ToolPlaces) -> String? {
        if let known = lock.withLock({ versions[key] }) { return known.isEmpty ? nil : known }
        var found = ""
        if let process = try? ToolProcess(tool: tool, arguments: ["--version"], directory: URL(filePath: "/"), timeout: 3, places: places) {
            var buffer = Data()
            func number(_ line: Data) -> String? {
                let text = String(decoding: line, as: UTF8.self)
                return text.range(of: #"[0-9]+\.[0-9]+[0-9A-Za-z.-]{0,20}"#, options: .regularExpression).map { String(text[$0]) }
            }
            found = (try? process.line(&buffer) { number($0) != nil }).flatMap(number) ?? ""
            process.finish()
        }
        lock.withLock { versions[key] = found }
        return found.isEmpty ? nil : found
    }

    static func text(_ failure: ToolFailure, _ tool: URL, version: String?, _ provider: Provider) -> String {
        let name = provider.name, full = version.map { "\(name) \($0)" } ?? name
        let who = "\(full) (\((tool.path as NSString).abbreviatingWithTildeInPath))"
        return switch failure {
        case .silent(let seconds): "\(who) did not answer within \(seconds) seconds. Check your internet connection. If that is fine, update \(name)."
        case .ended(let words): "\(who) stopped: \(words). Update \(name), or install it again."
        case .needsNode: "\(who) needs Node.js, and LimitBell did not find it. Install Node.js, or \(provider.instead)."
        case .tooOld: "\(who) is too old for LimitBell. Update \(name)."
        case .said(let words): "\(who) \(words)"
        case .signedOut: "\(full) is not signed in with a \(provider.account).\(provider.hint())"
        }
    }

    /// A path as one word for a shell, short if possible.
    static func word(_ path: String) -> String {
        let short = (path as NSString).abbreviatingWithTildeInPath
        return short.range(of: "[^A-Za-z0-9_./~+@-]", options: .regularExpression) != nil ? path.shellQuoted : short
    }
}
