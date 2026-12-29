import Foundation

/// Asks the installed Codex tool for its limits, over the protocol of `codex app-server`.
/// Codex uses its own login. LimitBell never sees or reads it.
nonisolated enum CodexReader {
    static func parse(_ line: Data, now: Date) throws -> UsageSnapshot {
        struct Reply: Decodable {
            struct Window: Decodable { var usedPercent: Double?; var windowDurationMins: Double?; var resetsAt: Double? }
            struct Limits: Decodable { var primary: Window?; var secondary: Window?; var planType: String? }
            struct Result: Decodable { var rateLimits: Limits?; var rateLimitsByLimitId: [String: Limits]? }
            struct Problem: Decodable { var message: String }
            var result: Result?
            var error: Problem?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else {
            throw ToolFailure.said("sent an answer that LimitBell does not understand.")
        }
        if let error = reply.error?.message {
            func says(_ texts: String...) -> Bool { texts.contains { error.localizedCaseInsensitiveContains($0) } }
            if says("unknown variant", "method not found") { throw ToolFailure.tooOld }
            if says("authentication required", "not logged in", "log in", "sign in", "unauthorized") { throw ToolFailure.signedOut }
            throw ToolFailure.said("answered: \(ToolProcess.short(error)). LimitBell will try again.")
        }
        guard let limits = reply.result?.rateLimitsByLimitId?["codex"] ?? reply.result?.rateLimits else {
            throw ToolFailure.said("reported no limits for this account.")
        }
        var snapshot = UsageSnapshot(capturedAt: now, plan: limits.planType)
        // Some plans have only a weekly window, so the length decides, not the position.
        for (window, fallback) in [(limits.primary, LimitKind.fiveHour), (limits.secondary, .weekly)] {
            guard let window, let used = window.usedPercent else { continue }
            let kind = window.windowDurationMins.map { $0 <= 1440 ? LimitKind.fiveHour : .weekly } ?? fallback
            snapshot[kind] = UsageWindow(usedPercentage: min(max(used, 0), 100), resetsAt: window.resetsAt.map { Date(timeIntervalSince1970: $0) })
        }
        return snapshot
    }

    static func read(places: ToolPlaces = ToolPlaces(), home: URL, total: TimeInterval = 30, turns: ToolTurns = .shared) async throws -> UsageSnapshot {
        try await ToolProcess.inBackground {
            guard FileManager.default.fileExists(atPath: home.path) else {
                throw ReadFailure(errorDescription: "The folder \(home.path) does not exist.")
            }
            return try turns.ask(places.codex, places, folder: home.path, provider: provider(home, places), total: total) { try read($0, places, home, timeout: $1) }
        }
    }

    private static func provider(_ home: URL, _ places: ToolPlaces) -> ToolTurns.Provider {
        ToolTurns.Provider(name: "Codex", missing: "Codex was not found on this Mac. Install Codex or the ChatGPT app, or set the times yourself.",
                           instead: "install the ChatGPT app, which has Codex inside", account: "ChatGPT account") {
            (home.path == places.home + "/.codex" ? "" : "CODEX_HOME=\(ToolTurns.word(home.path)) ") + "\($0) login"
        }
    }

    private static func read(_ tool: URL, _ places: ToolPlaces, _ home: URL, timeout: TimeInterval) throws -> UsageSnapshot {
        let process = try ToolProcess(tool: tool, arguments: ["app-server"], environment: ["CODEX_HOME": home.path], directory: URL(filePath: "/"),
                                      timeout: timeout, places: places)
        defer { process.finish() }
        struct Header: Decodable { var id: Int?; var method: String? }
        var buffer = Data()
        func reply(to id: Int) throws -> Data {
            try process.line(&buffer) {
                guard let header = try? JSONDecoder().decode(Header.self, from: $0) else { return false }
                return header.id == id && header.method == nil
            }
        }
        try process.send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"limitbell","title":"LimitBell","version":"1.1"}}}"#)
        _ = try reply(to: 1)
        try process.send(#"{"method":"initialized"}"#)
        try process.send(#"{"id":2,"method":"account/rateLimits/read"}"#)
        return try parse(reply(to: 2), now: Date())
    }
}
