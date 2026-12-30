import Foundation

/// What the settings window shows. The window is a program of its own, so that its memory is free again as soon as it closes.
/// Only LimitBell itself saves something: it sends this after each change, and the window answers with `SettingsChange`.
struct SettingsState: Codable, Equatable {
    var preferences = Preferences()
    var selectedAccount: UUID?
    /// Accounts, Tasks or General.
    var page = 0
    /// The accounts that have numbers.
    var withUsage: Set<UUID> = []
    var problems: [UUID: String] = [:]
    /// The accounts that nobody is signed in to, with the command for Terminal.
    var signedOut: [UUID: String] = [:]
    var signIn: SignInState?
    var bridgeStatus: [UUID: ToolSettingsFile.Connection] = [:]
    var taskStatus: [TaskHooks: ToolSettingsFile.Connection] = [:]
    var taskProblem: TaskProblem?
    var hasSeenCodexTask = false
    var opensAtLogin = false
    var loginProblem: String?
    var dataDirectory: URL
    /// The number of the last change that is already in here.
    var answered = 0
    /// How often the user has opened the window. An open one comes to the front.
    var openings = 0
}

struct TaskProblem: Codable, Equatable {
    var hooks: TaskHooks
    var text: String
}

/// What the user has done in the settings window. The other values belong to some kinds only.
struct SettingsChange: Codable {
    enum Kind: String, Codable {
        case preferences, select, page, add, remove, setFolder, clearUsage, connect, connectTasks, signIn, cancelSignIn, copyLink, openAtLogin, requestPermission, previewSound, refresh, quit
    }
    var kind: Kind
    var account: UUID?
    var page: Int?
    var isOn = false
    var folder: String?
    var provider: Provider?
    var hooks: TaskHooks?
    var preferences: Preferences?
    var number = 0
}

extension Preferences {
    /// Takes over what the settings window can change. An alarm can have changed in the panel in the meantime, so everything else stays.
    mutating func takeSettings(from new: Preferences) {
        for account in new.accounts {
            guard let i = accounts.firstIndex(where: { $0.id == account.id }) else { continue }
            (accounts[i].name, accounts[i].showsInMenuBar) = (account.name, account.showsInMenuBar)
            (accounts[i].limits, accounts[i].isAutomatic) = (account.limits, account.isAutomatic)
        }
        // An account that the window does not know yet stays behind the others.
        let order = new.accounts.map(\.id)
        accounts = order.compactMap { id in accounts.first { $0.id == id } } + accounts.filter { !order.contains($0.id) }
        (menuBarStyle, soundName, ringUntilStopped, snoozeMinutes) = (new.menuBarStyle, new.soundName, new.ringUntilStopped, new.snoozeMinutes)
        (eachTaskNotice, allTasksNotice, waitingNotice, taskMinutes) = (new.eachTaskNotice, new.allTasksNotice, new.waitingNotice, new.taskMinutes)
    }

    /// First the usual folder of each tool, also if no account uses it, because the desktop apps always use it. Then the other login folders of the accounts.
    func taskHooks(_ dataDirectory: URL) -> [TaskHooks] {
        TaskTool.allCases.flatMap { tool in
            var folders: [URL] = []
            for folder in ([tool.usualAccount] + users(of: tool)).compactMap(\.folderURL) where !folders.contains(folder) { folders.append(folder) }
            return folders.map { TaskHooks(tool: tool, loginFolder: $0, dataDirectory: dataDirectory) }
        }
    }

    private func users(of tool: TaskTool) -> [Account] { accounts.filter { $0.provider.source == tool.usualAccount.provider.source } }

    /// "Claude Code", or "Claude Code – Work, Private" with the names of the accounts in this folder.
    func title(_ hooks: TaskHooks) -> String {
        var names: [String] = []
        // A Codex and a ChatGPT account can have the same name.
        for account in users(of: hooks.tool) where account.folderURL == hooks.file.folder && !account.name.isEmpty && !names.contains(account.name) { names.append(account.name) }
        return names.isEmpty ? hooks.tool.title : "\(hooks.tool.title) – \(names.joined(separator: ", "))"
    }

    /// The connected folders that no account uses any more. Settings does not show them, so the user could not disconnect them.
    /// Never the usual folder, also if the file in the other folder is only a link to its file.
    func unusedTasks(_ status: [TaskHooks: ToolSettingsFile.Connection], _ dataDirectory: URL) -> [TaskHooks] {
        func path(_ hooks: TaskHooks) -> String { hooks.file.url.resolvingSymlinksInPath().path }
        let shown = taskHooks(dataDirectory).map(path)
        return status.filter { $0.value == .connected && !shown.contains(path($0.key)) }.map(\.key)
    }
}

extension TaskTool {
    /// An account in the folder that the tool uses if nobody names another one.
    var usualAccount: Account { Account(provider: self == .claude ? .claude : .codex) }
}

extension TaskHooks {
    var isUsual: Bool { file.folder == tool.usualAccount.folderURL }
}

extension SettingsState {
    /// The tasks are connected, but only in another folder. So nothing comes from the desktop app.
    func missesApp(_ hooks: TaskHooks) -> Bool {
        hooks.isUsual && taskStatus[hooks] == .notConnected && taskStatus.contains { $0.key.tool == hooks.tool && $0.value == .connected }
    }
}

extension Account {
    func bridge(_ dataDirectory: URL) -> StatusLineBridge? {
        guard provider.source == .claudeTool, let folderURL else { return nil }
        // The default folder keeps the place it had in version 1, so that an existing connection stays valid.
        return StatusLineBridge(claudeDirectory: folderURL, dataDirectory: folder == nil ? dataDirectory : dataDirectory.appending(path: "accounts/\(id.uuidString)"))
    }
}

/// Exchanges values between the two programs, each one as a line of JSON.
nonisolated final class MessageLine: @unchecked Sendable {
    private let input: FileHandle, output: FileHandle
    /// Only for the queue of `input`.
    private var buffer = Data()

    /// Both closures run on the main thread. `onLine` gets one message. `onEnd`: the other program has closed or stopped.
    init(input: FileHandle, output: FileHandle, onLine: @escaping @MainActor (Data) -> Void, onEnd: @escaping @MainActor () -> Void) {
        (self.input, self.output) = (input, output)
        // The other side can be gone already.
        _ = fcntl(output.fileDescriptor, F_SETNOSIGPIPE, 1)
        input.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard let self, !chunk.isEmpty else {
                handle.readabilityHandler = nil
                return DispatchQueue.main.async { MainActor.assumeIsolated(onEnd) }
            }
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[..<end])
                buffer = Data(buffer[(end + 1)...])
                DispatchQueue.main.async { MainActor.assumeIsolated { onLine(line) } }
            }
        }
    }

    @MainActor func send(_ message: some Encodable) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        try? output.write(contentsOf: data + [0x0A])
    }

    func close() {
        input.readabilityHandler = nil
        try? output.close()
    }
}
