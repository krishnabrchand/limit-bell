#if DEBUG
import AppKit

/// What a build for tests can do instead of its usual work.
enum DebugModes {
    /// True if LimitBell must not start as usual.
    static func run(_ store: AppStore) -> Bool {
        if let folder = UserDefaults.standard.string(forKey: "snapshots") {
            Snapshots.write(to: URL(filePath: folder))
            exit(0)
        }
        if let file = UserDefaults.standard.string(forKey: "toolCheck") {
            Task {
                func describe(_ name: String, _ read: () async throws -> UsageSnapshot?) async -> String {
                    do {
                        guard let usage = try await read() else { return "\(name): tool not found" }
                        return "\(name) \(usage.plan ?? "?"): " + LimitKind.allCases.map { kind in
                            "\(kind.shortTitle) \(usage[kind].map { "\($0.usedPercentage)% resets \($0.resetsAt?.formatted() ?? "not started")" } ?? "none")"
                        }.joined(separator: ", ")
                    } catch { return "\(name): \(error.localizedDescription)" }
                }
                async let claude = describe("Claude") {
                    guard let tool = ClaudeReader.findTool() else { return nil }
                    return try await ClaudeReader.read(tool: tool, configDirectory: nil, workDirectory: .temporaryDirectory.appending(path: "limitbell-work"))
                }
                async let codex = describe("Codex") {
                    guard let tool = CodexReader.findTool() else { return nil }
                    return try await CodexReader.read(tool: tool, home: Account(provider: .codex).folderURL!)
                }
                let text = await claude + "\n" + codex
                try? Data((text + "\n").utf8).write(to: URL(filePath: file))
                exit(0)
            }
            return true
        }
        if let file = UserDefaults.standard.string(forKey: "notificationCheck") {
            store.notifications.activate()
            store.notifications.requestPermission()
            RunLoop.main.run(until: .now + 12)
            let n = store.notifications
            try? Data("authorized: \(n.isAuthorized), denied: \(n.isDenied), error: \(n.requestError ?? "none")\n".utf8).write(to: URL(filePath: file))
            exit(0)
        }
        return false
    }
}
#endif
