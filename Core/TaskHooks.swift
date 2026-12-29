import Foundation

/// Adds LimitBell's own entries to the hooks of Claude Code or Codex, and removes them again. All other settings and hooks stay.
/// The tool then runs a small script when a task starts, stops or waits. The script leaves a few words in a file for LimitBell.
struct TaskHooks: Hashable, Codable {
    let file: ToolSettingsFile
    /// The same for all login folders of a tool.
    let folder: URL
    var tool: TaskTool { file.tool }

    init(tool: TaskTool, loginFolder: URL, dataDirectory: URL) {
        file = ToolSettingsFile(tool: tool, folder: loginFolder)
        folder = dataDirectory.appending(path: tool == .claude ? "claude-tasks" : "codex-tasks")
    }

    var scriptURL: URL { folder.appending(path: "hook.zsh") }
    var eventsURL: URL { folder.appending(path: "events") }

    /// With `isAsync`, the tool does not wait for the script. At the end of a session or a turn it has to, but only for some milliseconds.
    /// Codex stops hooks in the background when it closes.
    /// Codex asks the user again to trust a hook that has changed. So its events, its commands and their order must stay as they are.
    var events: [(name: String, isAsync: Bool)] {
        switch tool {
        case .claude: [("UserPromptSubmit", true), ("Stop", true), ("StopFailure", true), ("Interrupt", false), ("SessionEnd", false), ("Notification", true)]
        case .codex: [("UserPromptSubmit", true), ("PreModelRequest", true), ("PostModelRequest", true), ("PermissionRequest", true), ("SubagentStart", true),
                      ("SubagentStop", false), ("Stop", false), ("Interrupt", false), ("SessionEnd", false)]
        }
    }

    /// Does nothing if the script is gone, for example because the user has deleted LimitBell and its data.
    func command(_ event: String) -> String { "[ ! -r \(scriptURL.path.shellQuoted) ] || exec /bin/zsh -f \(scriptURL.path.shellQuoted) \(event)" }

    /// One file for each session and kind of event, so nothing grows. Hooks in the background can overtake each other: each file has
    /// the time of its event, and an older event never replaces a newer one.
    private static let claudeScript = #"""
    #!/bin/zsh -f
    # Installed by LimitBell. Claude Code runs it when a task starts, stops or waits for an answer.
    # It saves only the time, the event, the process id, the name of the project folder (not its path), and the kinds and states of
    # background tasks. No prompts and no answers.
    # The files stay on this Mac. It prints nothing and never reports an error, so Claude Code does not notice it.
    exec >/dev/null 2>&1
    zmodload zsh/datetime && zmodload zsh/files || exit 0
    now=$EPOCHREALTIME event=$1 dir=${0:h}/events
    export LC_ALL=C
    umask 077
    [[ -d $dir ]] || exit 0
    case $event in
    UserPromptSubmit) kind=start ;;
    Stop|StopFailure|Interrupt) kind=stop ;;
    Notification) kind=wait ;;
    SessionEnd) kind=end ;;
    *) exit 0 ;;
    esac

    # A quote inside a text has a backslash before it, so these find only the real fields. The tasks in the list can have the same fields.
    input=$(</dev/stdin)
    head=${input%%\"background_tasks\"*}
    [[ $head =~ '[{,][[:space:]]*"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9-]+)"' ]] || exit 0
    file=$dir/$match[1].$kind
    # From inside an agent. The session itself goes on.
    [[ $kind == (start|stop) && $head =~ '[{,][[:space:]]*"agent_id"[[:space:]]*:' ]] && exit 0

    name=${CLAUDE_PROJECT_DIR:t}
    text="$now $event $PPID ${name//[[:cntrl:]]/ }"
    if [[ $kind == stop && $input != *'"background_tasks":[]'* ]]; then
        tasks=$(print -rn -- $input | /usr/bin/plutil -extract background_tasks json -o - -)
        field() { print -rn -- $tasks | /usr/bin/plutil -extract $1 raw -o - - | /usr/bin/tr -cd 'A-Za-z0-9_ -' }
        for ((i = 0; i < 50; i++)); do
            type=$(field $i.type)
            [[ -n $type ]] || break
            text+=$'\n'$type$'\t'$(field $i.status)
        done
    fi

    [[ -r $file ]] && read -r old rest <$file && ((old > now)) && exit 0
    print -r -- $text >$dir/.new.$$ && zf_mv -f $dir/.new.$$ $file
    # Files of long ago, if LimitBell does not run any more.
    [[ $kind == end ]] && zf_rm -f $dir/*(ND.m+2)
    exit 0
    """# + "\n"

    /// Like the one for Claude Code. An agent has its own files, because Codex does not say at the end of a turn which agents still work.
    private static let codexScript = #"""
    #!/bin/zsh -f
    # Installed by LimitBell. Codex runs it when a task or an agent starts, stops or asks, and before and after each request to the model.
    # It saves only the time, the event, the process id, and the name of the project folder (not its path). No prompts and no answers.
    # The files stay on this Mac. It prints nothing and never reports an error, so Codex does not notice it.
    exec >/dev/null 2>&1
    zmodload zsh/datetime && zmodload zsh/files || exit 0
    now=$EPOCHREALTIME event=$1 dir=${0:h}/events
    export LC_ALL=C
    umask 077
    [[ -d $dir ]] || exit 0
    case $event in
    UserPromptSubmit|SubagentStart) kind=start ;;
    Stop|SubagentStop|Interrupt) kind=stop ;;
    PermissionRequest) kind=wait ;;
    PreModelRequest|PostModelRequest) kind=model ;;
    SessionEnd) kind=end ;;
    *) exit 0 ;;
    esac

    # A quote inside a text has a backslash before it, so these find only the real fields. The input of a tool can have the same fields.
    input=$(</dev/stdin)
    head=${input%%\"tool_input\"*}
    [[ $head =~ '[{,][[:space:]]*"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9-]+)"' ]] || exit 0
    file=$dir/$match[1]
    [[ $head =~ '[{,][[:space:]]*"agent_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9-]+)"' ]] && file+="~$match[1]"
    [[ $head =~ '[{,][[:space:]]*"cwd"[[:space:]]*:[[:space:]]*"(([^"\]|\\.)*)"' ]] && name=${${match[1]:t}//\\/}
    # After a failed request, Codex tries again, or the turn is over without another event.
    [[ $event == PostModelRequest && $head =~ '[{,][[:space:]]*"status"[[:space:]]*:[[:space:]]*"failed"' ]] && event=ModelFailed
    file+=.$kind

    [[ -r $file ]] && read -r old rest <$file && ((old > now)) && exit 0
    print -r -- "$now $event $PPID ${name//[[:cntrl:]]/ }" >$dir/.new.$$ && zf_mv -f $dir/.new.$$ $file
    # Files of long ago, if LimitBell does not run any more.
    [[ $kind == end ]] && zf_rm -f $dir/*(ND.m+2)
    exit 0
    """# + "\n"

    var script: String { tool == .claude ? Self.claudeScript : Self.codexScript }

    private func isOurs(_ handler: Any) -> Bool {
        guard let command = (handler as? [String: Any])?["command"] as? String else { return false }
        return command.contains(scriptURL.path.shellQuoted) || command.contains("/LimitBell/\(folder.lastPathComponent)/hook.zsh")
    }

    private func groups(_ settings: [String: Any]) throws -> [String: [[String: Any]]] {
        guard let hooks = settings["hooks"] else { return [:] }
        guard let groups = hooks as? [String: [[String: Any]]] else {
            throw ToolSettingsFile.Problem(errorDescription: "\(tool.title)'s \(tool.settingsFile) has hooks that LimitBell does not understand. LimitBell did not change it.")
        }
        return groups
    }

    private func withoutOurs(_ groups: [String: [[String: Any]]]) -> [String: [[String: Any]]] {
        var result = groups
        for (event, list) in groups {
            let kept: [[String: Any]] = list.compactMap { group in
                guard let handlers = group["hooks"] as? [Any], handlers.contains(where: isOurs) else { return group }
                var group = group
                let others = handlers.filter { !isOurs($0) }
                group["hooks"] = others
                return others.isEmpty ? nil : group
            }
            result[event] = kept.isEmpty && !list.isEmpty ? nil : kept
        }
        return result
    }

    var status: ToolSettingsFile.Connection {
        guard file.folderExists else { return .folderMissing }
        guard let settings = try? file.read(), let groups = try? groups(settings) else { return .unreadableSettings }
        let isConnected = events.allSatisfy { event in
            groups[event.name]?.contains { ($0["hooks"] as? [[String: Any]])?.contains { $0["command"] as? String == command(event.name) } ?? false } ?? false
        }
        return isConnected ? .connected : .notConnected
    }

    func installScript() throws {
        try FileManager.default.createDirectory(at: eventsURL, withIntermediateDirectories: true)
        try Data(script.utf8).write(to: scriptURL, options: .atomic)
    }

    func connect() throws {
        guard file.folderExists else { throw ToolSettingsFile.Problem(errorDescription: "The folder \(file.folder.path) does not exist.") }
        var settings = try file.read()
        var groups = try withoutOurs(groups(settings))
        try installScript()
        guard status != .connected else { return }
        for event in events {
            var handler: [String: Any] = ["type": "command", "command": command(event.name)]
            if event.isAsync { (handler["async"], handler["timeout"]) = (true, 10) }
            var group: [String: Any] = ["hooks": [handler]]
            if event.name == "Notification" { group["matcher"] = "permission_prompt|agent_needs_input|elicitation_dialog|elicitation_url_dialog" }
            // Behind the hooks of the user, because Codex knows a trusted hook by its place too.
            groups[event.name, default: []].append(group)
        }
        settings["hooks"] = groups
        try file.write(settings)
    }

    func disconnect() throws {
        var settings = try file.read()
        let old = try groups(settings), new = withoutOurs(old)
        guard old.values.joined().contains(where: { ($0["hooks"] as? [Any])?.contains(where: isOurs) ?? false }) else { return }
        settings["hooks"] = new.isEmpty ? nil : new
        try file.write(settings)
    }
}
