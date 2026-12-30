import Foundation

/// Asks the installed Claude Code tool for the plan limits. It sends no message, so it uses no tokens.
/// Anthropic marks this request as experimental. The status line is the documented backup.
nonisolated enum ClaudeReader {
    /// Starts Claude Code without the user's hooks, MCP servers and skills, and without saving a session.
    static let arguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
        "--strict-mcp-config", "--disable-slash-commands", "--settings", #"{"disableAllHooks":true}"#,
    ]

    private struct Reply: Decodable {
        struct Window: Decodable { var utilization: Double?; var resets_at: String? }
        struct Limits: Decodable { var five_hour: Window?; var seven_day: Window? }
        struct Usage: Decodable { var subscription_type: String?; var rate_limits_available: Bool?; var rate_limits: Limits? }
        struct Response: Decodable { var request_id: String?; var error: String?; var response: Usage? }
        var type: String
        var response: Response?
    }

    static func parse(_ line: Data, now: Date) throws -> UsageSnapshot {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: line).response else {
            throw ToolFailure.said("sent an answer that LimitBell does not understand.")
        }
        if let error = reply.error {
            throw error.localizedCaseInsensitiveContains("unsupported control request") ? ToolFailure.tooOld : .said("answered: \(ToolProcess.short(error)). LimitBell will try again.")
        }
        func window(_ w: Reply.Window?) -> UsageWindow? {
            guard let w, let used = w.utilization else { return nil }
            return UsageWindow(usedPercentage: min(max(used, 0), 100), resetsAt: w.resets_at.flatMap(date))
        }
        let snapshot = UsageSnapshot(capturedAt: now, fiveHour: window(reply.response?.rate_limits?.five_hour),
                                     weekly: window(reply.response?.rate_limits?.seven_day), plan: reply.response?.subscription_type)
        // Signed in, on a plan without limits.
        if snapshot.plan != nil, reply.response?.rate_limits_available == false { return snapshot }
        guard snapshot.fiveHour != nil || snapshot.weekly != nil else {
            throw snapshot.plan == nil ? ToolFailure.signedOut : .said("reported no limits just now. LimitBell will try again.")
        }
        return snapshot
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    /// If Claude Code notes an account next to its settings. For the usual login that is in the home folder. The login itself is in the keychain.
    /// A free account leaves this note too, although it cannot use Claude Code. LimitBell only looks for the name of the field.
    static func notesAccount(in folder: URL) -> Bool {
        (try? Data(contentsOf: folder.appending(path: ".claude.json"), options: .mappedIfSafe))?.range(of: Data("\"oauthAccount\"".utf8)) != nil
    }

    /// `configDirectory` is nil for the default login. Naming the default folder would select another login.
    static func read(places: ToolPlaces = ToolPlaces(), configDirectory: URL?, workDirectory: URL, total: TimeInterval = 30, turns: ToolTurns = .shared) async throws -> UsageSnapshot {
        try await ToolProcess.inBackground {
            if let configDirectory, !FileManager.default.fileExists(atPath: configDirectory.path) {
                throw ReadFailure(errorDescription: "The folder \(configDirectory.path) does not exist.")
            }
            // An empty folder of our own, so that no project settings apply.
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
            return try turns.ask(places.claude, places, folder: configDirectory?.path ?? "", provider: .claude(configDirectory, home: places.home), total: total) {
                try read($0, places, configDirectory, workDirectory, timeout: $1)
            }
        }
    }

    private static func read(_ tool: URL, _ places: ToolPlaces, _ configDirectory: URL?, _ workDirectory: URL, timeout: TimeInterval) throws -> UsageSnapshot {
        let process = try ToolProcess(tool: tool, arguments: arguments, environment: ToolTurns.Provider.claude(configDirectory).environment,
                                      directory: workDirectory, timeout: timeout, places: places)
        defer { process.finish() }
        var buffer = Data()
        func reply(to id: String) throws -> Data {
            try process.line(&buffer) {
                guard let reply = try? JSONDecoder().decode(Header.self, from: $0) else { return false }
                return reply.type == "control_response" && reply.response?.request_id == id
            }
        }
        try process.send(#"{"type":"control_request","request_id":"1","request":{"subtype":"initialize"}}"#)
        _ = try reply(to: "1")
        try process.send(#"{"type":"control_request","request_id":"2","request":{"subtype":"get_usage"}}"#)
        return try parse(reply(to: "2"), now: Date())
    }

    private struct Header: Decodable {
        struct Response: Decodable { var request_id: String? }
        var type: String
        var response: Response?
    }
}
