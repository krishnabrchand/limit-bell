import Foundation

/// Where the tools of the providers usually are. An app does not know the PATH of the user's shell, and LimitBell does not start that shell.
nonisolated struct ToolPlaces {
    var home = NSHomeDirectory()
    var system = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
    var apps = ["/Applications", "~/Applications"]

    var usualCodexHome: String { home + "/.codex" }

    /// `*` stands for all versions, the newest first.
    private static let personal = [
        "~/.npm-global/bin", "~/.bun/bin", "~/.volta/bin", "~/Library/pnpm/bin", "~/Library/pnpm", "~/.yarn/bin", "~/n/bin",
        "~/.nvm/versions/node/*/bin", "~/.config/nvm/versions/node/*/bin",
        "~/Library/Application Support/fnm/node-versions/*/installation/bin", "~/.local/share/fnm/node-versions/*/installation/bin",
        "~/.fnm/node-versions/*/installation/bin",
        "~/.asdf/installs/nodejs/*/bin", "~/.asdf/shims", "~/.nodenv/versions/*/bin",
        "~/.local/share/mise/installs/node/*/bin", "~/.local/share/mise/shims",
    ]
    private var folders: [String] { ["~/.local/bin"] + system + Self.personal }

    var claude: [URL] { find((folders + ["~/.claude/local"]).map { $0 + "/claude" }) }
    var codex: [URL] {
        let inApps = apps.flatMap { folder in ["ChatGPT", "Codex"].map { "\(folder)/\($0).app/Contents/Resources" } }
        return find((folders + ["~/.codex/packages/standalone/current/bin"]).map { $0 + "/codex" } + inApps.flatMap { [$0 + "/codex-cli/bin/codex", $0 + "/codex"] })
    }

    /// The PATH for a tool. One that was installed with npm needs `node`. The right one is mostly next to it.
    func path(for tool: URL) -> String {
        let own = [tool, tool.resolvingSymlinksInPath()].map { $0.deletingLastPathComponent().path }
        let node = find(folders.map { $0 + "/node" }).map { $0.deletingLastPathComponent().path }
        var seen = Set<String>()
        return (own + system + ["/usr/bin", "/bin"] + node).filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    /// Each program only once, also if it has several names.
    private func find(_ patterns: [String]) -> [URL] {
        var seen = Set<String>()
        return patterns.flatMap(expand).map { URL(filePath: $0) }.filter {
            let file = $0.resolvingSymlinksInPath()
            return (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
                && FileManager.default.isExecutableFile(atPath: file.path) && seen.insert(file.path).inserted
        }
    }

    private func expand(_ pattern: String) -> [String] {
        let full = pattern.hasPrefix("~") ? home + pattern.dropFirst() : pattern
        guard let star = full.range(of: "/*/") else { return [full] }
        let folder = String(full[..<star.lowerBound])
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(folder)/\($0)/\(full[star.upperBound...])" }
    }
}
