import Foundation
import Testing

/// A home folder with stand-in tools. The tests never start the real ones.
struct StandInHome {
    let url: URL
    var places: ToolPlaces { ToolPlaces(home: url.path, system: [url.path + "/system"], apps: [url.path + "/Applications"]) }
    var codexHome: URL { url.appending(path: ".codex") }

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: codexHome, withIntermediateDirectories: true)
    }

    @discardableResult func add(_ path: String, _ body: String, first: String = "#!/bin/sh") throws -> String {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((first + "\n" + body).utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file.path
    }

    /// Each start of a tool with this body leaves a line in a file.
    func counted(_ name: String, _ body: String) -> String { "[ \"$1\" = app-server ] && echo x >> '\(url.path)/\(name)'\n" + body }
    func starts(_ name: String) -> Int { (try? String(contentsOf: url.appending(path: name), encoding: .utf8))?.count { $0 == "x" } ?? 0 }

    func read(home: URL? = nil, total: TimeInterval = 12, turns: ToolTurns = ToolTurns()) async throws -> UsageSnapshot {
        try await CodexReader.read(places: places, home: home ?? codexHome, total: total, turns: turns)
    }

    func problem(home: URL? = nil, total: TimeInterval = 12, turns: ToolTurns = ToolTurns()) async -> String {
        do { return "no problem: \(try await read(home: home, total: total, turns: turns))" } catch { return error.localizedDescription }
    }

    /// The command for Terminal, if nobody is signed in.
    func command(home: URL? = nil) async -> String? {
        do { _ = try await read(home: home); return nil } catch { return (error as? ReadFailure).flatMap { $0.isSignedOut ? $0.command : nil } }
    }
}

@MainActor struct ToolTests {
    nonisolated static let version = "[ \"$1\" = --version ] && { echo 'codex-cli 9.8.7'; exit; }\n"
    nonisolated static func answers(_ second: String) -> String {
        version + "read a; echo '{\"method\":\"note\"}'; echo '{\"id\":1,\"result\":{}}'; read b; read c\ncase \"$c\" in *rateLimits/read*) echo \"\(second)\";; esac"
    }
    nonisolated static let good = answers(#"{\"id\":2,\"result\":{\"rateLimits\":{\"planType\":\"$(basename "$CODEX_HOME")\"}}}"#)
    nonisolated static let signedOut = answers(#"{\"error\":{\"code\":-32600,\"message\":\"codex account authentication required to read rate limits\"},\"id\":2}"#)
    nonisolated static let old = version + "echo 'Error: stdin is not a terminal' >&2; exit 1"
    nonisolated static let broken = version + "echo 'Error: Cannot find module x' >&2; exit 1"
    /// Its own child keeps the pipes open.
    nonisolated static let silent = version + "sleep 40"

    @Test func readsThroughTheProtocol() async throws {
        let home = try StandInHome()
        try home.add(".local/bin/codex", Self.good)
        #expect(try await home.read().plan == ".codex")
    }

    @Test(arguments: [old, broken, signedOut, answers(#"{\"id\":2,\"result\":{}}"#), answers(#"{\"id\":2,\"error\":{\"message\":\"unknown variant\"}}"#)])
    func aBadToolDoesNotHideAGoodOne(_ bad: String) async throws {
        let home = try StandInHome(), turns = ToolTurns()
        try home.add("system/codex", home.counted("bad", bad))
        try home.add("Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", Self.good)
        for _ in 1...3 { #expect(try await home.read(turns: turns).plan == ".codex") }
        // The good one is asked first from then on.
        #expect(home.starts("bad") == 1)
    }

    @Test func aSilentToolCostsLittle() async throws {
        let home = try StandInHome(), turns = ToolTurns()
        try home.add("system/codex", home.counted("silent", Self.silent))
        try home.add(".bun/bin/codex", Self.good)
        var start = Date()
        #expect(try await home.read(total: 6, turns: turns).plan == ".codex")
        #expect(-start.timeIntervalSinceNow < 5)
        start = Date()
        #expect(try await home.read(total: 6, turns: turns).plan == ".codex")
        #expect(-start.timeIntervalSinceNow < 1.5 && home.starts("silent") == 1)
        // A clear answer counts, and then the silent one is not asked again for a while.
        try home.add(".bun/bin/codex", Self.signedOut)
        #expect(await home.problem(total: 6, turns: turns).contains("is not signed in"))
        #expect(home.starts("silent") == 1)
    }

    @Test func allToolsTogetherHaveOneLimit() async throws {
        let home = try StandInHome()
        for folder in ["system", ".local/bin", ".bun/bin", ".volta/bin"] { try home.add(folder + "/codex", Self.silent) }
        let start = Date(), problem = await home.problem(total: 3)
        #expect(-start.timeIntervalSinceNow < 7)
        #expect(problem.hasPrefix("Codex 9.8.7 (") && problem.contains("did not answer within 1 seconds"))
    }

    @Test func tellsTheReason() async throws {
        func problem(_ body: String, first: String = "#!/bin/sh") async throws -> (String, String) {
            let home = try StandInHome(), path = try home.add("system/codex", body, first: first)
            return (await home.problem(total: 3), path)
        }
        var (text, path) = try await problem(Self.old)
        #expect(text == "Codex 9.8.7 (\(path)) is too old for LimitBell. Update Codex.")
        (text, path) = try await problem(Self.broken)
        #expect(text == "Codex 9.8.7 (\(path)) stopped: Error: Cannot find module x. Update Codex, or install it again.")
        (text, path) = try await problem("exit 3")
        #expect(text == "Codex (\(path)) stopped: no reason given (code 3). Update Codex, or install it again.")
        (text, path) = try await problem(Self.signedOut)
        #expect(text == "Codex 9.8.7 is not signed in with a ChatGPT account.")
        (text, path) = try await problem("exit", first: "#!/nowhere/bin/node")
        #expect(text == "Codex (\(path)) needs Node.js, and LimitBell did not find it. Install Node.js, or install the ChatGPT app, which has Codex inside.")
        #expect(await (try StandInHome()).problem().hasPrefix("Codex was not found on this Mac."))
    }

    @Test func namesTheSecondLoginFolder() async throws {
        let home = try StandInHome(), path = try home.add("system/codex", Self.signedOut)
        let second = home.url.appending(path: "my work")
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        #expect(await home.command(home: second) == "CODEX_HOME='\(second.path)' \(path) login")
        #expect(await home.command() == "\(path) login")
        // Nobody has used Codex on this Mac yet.
        try FileManager.default.removeItem(at: home.codexHome)
        #expect(await home.command() == "\(path) login")
        #expect(await home.problem(home: home.url.appending(path: "gone")).hasSuffix("does not exist."))
        #expect(ToolTurns.word(NSHomeDirectory() + "/.codex-work") == "~/.codex-work")
    }

    @Test func findsNodeForAToolFromNPM() async throws {
        let home = try StandInHome()
        // The stand-in for `node` runs the script with a shell.
        try home.add(".npm-global/bin/codex", Self.good, first: "#!/usr/bin/env node")
        let text = await home.problem()
        #expect(text.contains("needs Node.js"), "\(text)")
        try home.add(".nvm/versions/node/v9.0.0/bin/node", "exec /bin/sh \"$@\"")
        #expect(try await home.read().plan == ".codex")
    }

    @Test func looksInTheUsualPlaces() throws {
        let home = try StandInHome()
        let paths = [
            ".local/bin/codex", "system/codex", "Library/pnpm/bin/codex", ".nvm/versions/node/v22.1.0/bin/codex", ".nvm/versions/node/v9.11.0/bin/codex",
            "Library/Application Support/fnm/node-versions/v20.0.0/installation/bin/codex", ".asdf/installs/nodejs/20.0.0/bin/codex", ".asdf/shims/codex",
            ".local/share/mise/installs/node/20.0.0/bin/codex", ".local/share/mise/shims/codex", ".codex/packages/standalone/current/bin/codex",
            "Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", "Applications/Codex.app/Contents/Resources/codex",
        ]
        for path in paths { try home.add(path, "exit") }
        // A second name for the same tool, a folder and a file that is no program do not count.
        try FileManager.default.createDirectory(at: home.url.appending(path: ".bun/bin/codex"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.url.appending(path: ".volta/bin"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.url.appending(path: ".volta/bin/codex"), withDestinationURL: home.url.appending(path: "system/codex"))
        #expect(home.places.codex.map { String($0.path.dropFirst(home.url.path.count + 1)) } == paths)
        try home.add(".claude/local/claude", "exit")
        #expect(home.places.claude.count == 1)
    }

    @Test func showsNoSecrets() {
        let short = ToolProcess.short
        #expect(short("warn\n\u{1B}[31mError: bad token=abc123 for me@example.com\u{1B}[0m\nat x") == "Error: bad token … for …")
        #expect(short("error: GET https://x.y/z?key=1 with Bearer abc.def") == "error: GET https://x.y/z?… with Bearer …")
        #expect(short("error sk-proj-0123456789abcdefghijklmn failed") == "error … failed")
        #expect(short("Error: Missing optional dependency @openai/codex-darwin-arm64. Reinstall Codex: npm install -g @openai/codex@latest").hasPrefix("Error: Missing optional dependency @openai/codex-darwin-arm64"))
        #expect(short(String(repeating: "word ", count: 100)).count <= 161)
    }
}
