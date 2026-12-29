import Foundation

/// The tools that can tell LimitBell about their tasks.
nonisolated enum TaskTool: String, Codable, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }
    /// For the texts of the alarms.
    var name: String { self == .claude ? "Claude" : "Codex" }
    var title: String { self == .claude ? "Claude Code" : "Codex" }
    /// The desktop app that runs the tool too. It always uses the usual folder.
    var app: String { self == .claude ? "Claude" : "ChatGPT" }
    /// The file with the hooks, in the login folder.
    var settingsFile: String { self == .claude ? "settings.json" : "hooks.json" }
}

/// The file with the hooks in one login folder: settings.json of Claude Code, which also has the status line, or hooks.json of Codex.
struct ToolSettingsFile: Hashable, Codable {
    enum Connection: String, Codable { case notConnected, connected, folderMissing, unreadableSettings }
    struct Problem: LocalizedError { var errorDescription: String? }

    var tool = TaskTool.claude
    let folder: URL
    var url: URL { folder.appending(path: tool.settingsFile) }
    var folderExists: Bool { FileManager.default.fileExists(atPath: folder.path) }
    /// A setting of Claude Code.
    var hooksDisabled: Bool { tool == .claude && (try? read())?["disableAllHooks"] as? Bool == true }

    func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Problem(errorDescription: "\(tool.title)'s \(tool.settingsFile) is not valid JSON. LimitBell did not change it.")
        }
        return object
    }

    /// Backs up the file next to itself, then replaces it. Follows a symbolic link and keeps permissions.
    func write(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        let target = url.resolvingSymlinksInPath()
        var permissions: Any?
        if fm.fileExists(atPath: target.path) {
            permissions = try fm.attributesOfItem(atPath: target.path)[.posixPermissions]
            let stamp = Format.fileStamp(Date())
            var backup = folder.appending(path: "\(tool.settingsFile).limitbell-\(stamp).bak")
            var n = 1
            while fm.fileExists(atPath: backup.path) {
                n += 1
                backup = folder.appending(path: "\(tool.settingsFile).limitbell-\(stamp)-\(n).bak")
            }
            try fm.copyItem(at: target, to: backup)
        }
        var data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        try data.write(to: target, options: .atomic)
        if let permissions { try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path) }
    }
}

extension String {
    /// As one word for a shell.
    nonisolated var shellQuoted: String { "'" + replacingOccurrences(of: "'", with: #"'\''"#) + "'" }
}
