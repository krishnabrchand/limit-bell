import Foundation

/// Connects LimitBell to the Claude Code status line, and disconnects it again.
/// An existing status line is kept: the script passes its input on and prints its output.
struct StatusLineBridge {
    var claudeDirectory = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude")
    var dataDirectory = URL.applicationSupportDirectory.appending(path: "LimitBell")

    private var file: ToolSettingsFile { ToolSettingsFile(folder: claudeDirectory) }
    var settingsURL: URL { file.url }
    var usageURL: URL { dataDirectory.appending(path: "usage.json") }
    var scriptURL: URL { dataDirectory.appending(path: "statusline.sh") }
    private var previousCommandURL: URL { dataDirectory.appending(path: "previous-command") }
    private var previousStatusLineURL: URL { dataDirectory.appending(path: "previous-statusline.json") }

    var command: String { "/bin/sh " + scriptURL.path.shellQuoted }

    static let script = #"""
    #!/bin/sh
    # Installed by LimitBell. Saves Claude usage limits for the menu bar app.
    # Only the "rate_limits" part of the input is stored, and it stays on this Mac.
    # Never run inside itself, whatever the previous command is.
    [ -z "$LIMITBELL_STATUSLINE" ] || exit 0
    export LIMITBELL_STATUSLINE=1
    dir=$(dirname "$0")
    input=$(cat)

    limits=$(printf '%s' "$input" | /usr/bin/plutil -extract rate_limits json -o - - 2>/dev/null) || limits=
    case "$limits" in
    "{"*)
        tmp="$dir/usage.json.$$"
        trap 'rm -f "$tmp"' EXIT
        printf '{"captured_at":%s,"rate_limits":%s}\n' "$(date +%s)" "$limits" >"$tmp" && mv -f "$tmp" "$dir/usage.json"
        ;;
    esac

    # A status line that was there before LimitBell keeps working.
    if [ -s "$dir/previous-command" ]; then
        printf '%s' "$input" | /bin/sh "$dir/previous-command"
        exit $?
    fi

    used() {
        printf '%s' "$limits" | /usr/bin/plutil -extract "$1.used_percentage" raw -o - - 2>/dev/null
    }
    [ -n "$limits" ] || exit 0
    five=$(used five_hour) && LC_ALL=C /usr/bin/printf '5h %.0f%%  ' "$five"
    week=$(used seven_day) && LC_ALL=C /usr/bin/printf 'week %.0f%%' "$week"
    echo
    """# + "\n"

    private func isOurs(_ statusLine: Any?) -> Bool {
        guard let other = (statusLine as? [String: Any])?["command"] as? String else { return false }
        return other == command || other.contains(scriptURL.path)
    }

    var status: ToolSettingsFile.Connection {
        guard file.folderExists else { return .folderMissing }
        guard let settings = try? file.read() else { return .unreadableSettings }
        return isOurs(settings["statusLine"]) ? .connected : .notConnected
    }

    /// The status line of another tool that would be kept when connecting.
    var otherCommand: String? {
        guard let line = (try? file.read())?["statusLine"] as? [String: Any], !isOurs(line) else { return nil }
        return line["command"] as? String
    }

    func installScript() throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try Data(Self.script.utf8).write(to: scriptURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
    }

    func connect() throws {
        guard file.folderExists else {
            throw ToolSettingsFile.Problem(errorDescription: "The folder \(claudeDirectory.path) does not exist.")
        }
        var settings = try file.read()
        try installScript()
        guard !isOurs(settings["statusLine"]) else { return }

        let fm = FileManager.default
        try? fm.removeItem(at: previousCommandURL)
        try? fm.removeItem(at: previousStatusLineURL)
        var statusLine = settings["statusLine"] as? [String: Any] ?? [:]
        // A copied settings file can hold the line of another LimitBell account; that one is replaced.
        if let old = statusLine["command"] as? String, old.contains("/LimitBell/"), old.contains("statusline.sh") {
            statusLine["command"] = nil
        } else if !statusLine.isEmpty {
            try JSONSerialization.data(withJSONObject: statusLine).write(to: previousStatusLineURL, options: .atomic)
            if let old = statusLine["command"] as? String {
                try Data((old + "\n").utf8).write(to: previousCommandURL, options: .atomic)
            }
        }
        // Padding and other options of the existing status line stay as they are.
        statusLine["type"] = "command"
        statusLine["command"] = command
        settings["statusLine"] = statusLine
        try file.write(settings)
    }

    func disconnect() throws {
        var settings = try file.read()
        guard isOurs(settings["statusLine"]) else { return }
        if let data = try? Data(contentsOf: previousStatusLineURL),
           let previous = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            settings["statusLine"] = previous
        } else {
            settings["statusLine"] = nil
        }
        try file.write(settings)
        try? FileManager.default.removeItem(at: previousCommandURL)
        try? FileManager.default.removeItem(at: previousStatusLineURL)
    }
}
