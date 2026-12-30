import SwiftUI

extension Provider {
    var color: Color {
        switch self {
        case .chatGPT: .green
        case .codex: .indigo
        case .claude: .orange
        case .gemini: .blue
        }
    }
}

struct AccountsView: View {
    @Environment(SettingsStore.self) private var store
    @State private var removing: Account?

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $store.selectedAccount) {
                    ForEach(store.preferences.accounts) { account in
                        HStack(spacing: 7) {
                            Circle().fill(account.provider.color).frame(width: 9, height: 9)
                            Text(account.title).lineLimit(1)
                        }
                        .tag(account.id)
                        .contextMenu { Button("Remove…", role: .destructive) { removing = account } }
                    }
                    .onMove { store.preferences.accounts.move(fromOffsets: $0, toOffset: $1) }
                }
                .onDeleteCommand { removing = selected }
                Divider()
                HStack {
                    Menu("Add account", systemImage: "plus") {
                        ForEach(Provider.allCases) { provider in Button(provider.title) { store.addAccount(provider) } }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    Spacer()
                    Button("Remove account", systemImage: "trash") { removing = selected }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help("Remove the selected account")
                        .disabled(selected == nil)
                }
                .padding(8)
            }
            .frame(width: 190)
            Divider()
            if let account = selected {
                AccountDetail(account: binding(account)) { removing = account }
                    .id(account.id)
            } else {
                ContentUnavailableView("No account selected", systemImage: "person.crop.circle")
            }
        }
        .onAppear {
            store.refresh()
            if selected == nil { store.selectedAccount = store.preferences.accounts.first?.id }
        }
        .confirmationDialog("Remove \(removing?.title ?? "account")?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { account in
            Button("Remove", role: .destructive) { store.removeAccount(account) }
        } message: { account in
            Text("LimitBell forgets its times and alarms. Your account at \(account.provider.title) does not change.")
        }
    }

    /// Stays valid for a view that is still on screen when its account is deleted.
    private func binding(_ account: Account) -> Binding<Account> {
        Binding { store.preferences.accounts.first { $0.id == account.id } ?? account } set: { new in store.change(account) { $0 = new } }
    }

    private var selected: Account? { store.preferences.accounts.first { $0.id == store.selectedAccount } }
}

struct AccountDetail: View {
    @Environment(SettingsStore.self) private var store
    @Binding var account: Account
    let onRemove: () -> Void
    @State private var asksToReplace = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Provider", value: account.provider.title)
                TextField("Name", text: $account.name, prompt: Text("For example Work or Private"))
                Toggle("Show in the menu bar", isOn: $account.showsInMenuBar)
            }
            Section("Usage") {
                Picker("Limits on this plan", selection: $account.limits) {
                    Text(account.isAutomatic && account.provider.source != nil ? "As reported" : "5-hour and weekly").tag(PlanLimits?.none)
                    Text("Weekly only").tag(PlanLimits?.some(.weeklyOnly))
                    Text("No limits").tag(PlanLimits?.some(.noLimits))
                }
                if account.limits == .noLimits {
                    note("LimitBell shows no bars and rings no reset or usage alarms for this account.")
                } else if account.provider.source == nil {
                    note("Google offers no official way for other apps to read Gemini usage. Set the reset times with Adjust in the panel. Alarms work as usual.")
                } else {
                    Toggle(isOn: $account.isAutomatic) {
                        Text("Read usage automatically")
                        Text(sourceText)
                    }
                    if account.isAutomatic { source } else { note("Set the reset times with Adjust in the panel. Alarms work as usual.") }
                }
            }
            Section {
                Button("Remove account…", role: .destructive) { onRemove() }
            }
        }
        .formStyle(.grouped)
    }

    private var sourceText: String {
        switch account.provider {
        case .claude: "From the Claude Code tool on this Mac, once a minute. It uses no tokens."
        case .codex: "From the Codex tool on this Mac, once a minute."
        default: "From the Codex tool on this Mac. OpenAI is moving ChatGPT and Codex to one shared allowance on Plus, Pro and Business plans. Quick text chats do not count."
        }
    }

    @ViewBuilder private var source: some View {
        LabeledContent("Account folder") {
            HStack {
                Text(account.folder ?? account.provider.defaultFolder ?? "").lineLimit(1).truncationMode(.middle)
                Button("Choose…", action: chooseFolder)
                if account.folder != nil { Button("Default") { store.setFolder(nil, for: account) } }
            }
        }
        signIn
        if account.provider == .claude { claudeConnection }
        Button("Clear saved usage") { store.clearUsage(account) }
        .disabled(!store.hasUsage(account))
        .help("Use this after you sign in with another login in the same folder.")
    }

    @ViewBuilder private var signIn: some View {
        let state = store.state.signIn.flatMap { $0.account == account.id ? $0 : nil }
        if let state, state.isWaiting {
            LabeledContent {
                HStack {
                    Button(state.isCopied ? "Link copied" : "Copy link") { store.copyLink() }.disabled(!state.hasLink)
                    Button("Cancel") { store.cancelSignIn() }
                }
                .fixedSize()
            } label: {
                Text("Finish the sign-in in your browser")
                if let note = account.provider.signInNote { Text(note) }
                if state.hasLink { Text("Does the browser have the wrong account? Copy the link and open it in a private window.") }
            }
            if account.provider == .claude { noLimitsButton }
        } else {
            let folder = store.preferences.newFolder(for: account) ?? ""
            if let other = store.preferences.accountSharingFolder(with: account) {
                Text("“\(other.title)” already uses this login. Sign in with the other account. LimitBell makes the new folder \(folder) for it.")
                    .font(.callout).foregroundStyle(.orange)
                signInButton(state, "Sign in…", command: newFolderCommand(folder), note: "Or type this in Terminal, and then choose the new folder above:", isMissing: true) { store.signIn(account) }
            } else {
                if let problem = store.problems[account.id], state == nil || store.state.signedOut[account.id] == nil {
                    Text(problem).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                }
                if let command = store.state.signedOut[account.id] {
                    signInButton(state, "Sign in…", command: state?.command ?? command, note: "Or type this in Terminal:", isMissing: true) { store.signIn(account) }
                } else if store.hasUsage(account) {
                    signInButton(state, "Sign in with another account…", command: state?.command, note: "Or type this in Terminal:") { asksToReplace = true }
                        .confirmationDialog("Sign in with another account?", isPresented: $asksToReplace) {
                            Button("Sign in") { store.signIn(account, replaces: true) }
                        } message: { Text(replacement) }
                }
            }
        }
    }

    @ViewBuilder private func signInButton(_ state: SignInState?, _ title: String, command: String?, note text: String, isMissing: Bool = false, action: @escaping () -> Void) -> some View {
        if let problem = state?.problem { Text(problem).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
        // Not for "Sign in with another account…": the question behind it has this note, and the plan has limits.
        if isMissing, let text = account.provider.signInNote { note(text) }
        HStack {
            Button(title, action: action).disabled(store.state.signIn?.isWaiting == true)
            if isMissing, account.provider == .claude { noLimitsButton }
        }
        if let command {
            VStack(alignment: .leading, spacing: 4) {
                note(text)
                Text(command).font(.callout.monospaced()).textSelection(.enabled)
            }
        }
    }

    private var noLimitsButton: some View { Button("Plan has no limits") { account.limits = .noLimits } }

    /// What the user has to know before another account takes the place of this one.
    private var replacement: String {
        let isClaude = account.provider == .claude, isUsual = account.folderURL == Account(provider: account.provider).folderURL
        return "The new account replaces the login in \(account.folder ?? account.provider.defaultFolder ?? ""). \(isClaude ? "Claude Code" : "Codex") then uses the new account in Terminal"
            + (isUsual ? isClaude ? " and in the Code part of the Claude app." : " and in the ChatGPT app." : " with this folder.")
            + (account.provider.signInNote.map { " " + $0 } ?? "") + " LimitBell clears the saved numbers of the old one.\n\nTo keep both, click Cancel and add a second account."
    }

    @ViewBuilder private var claudeConnection: some View {
        let status = store.bridgeStatus[account.id]
        let bridge = store.bridge(for: account)
        LabeledContent {
            HStack {
                Text((status ?? .notConnected).title(.claude))
                if status == .connected {
                    Button("Disconnect") { store.setConnected(false, account) }
                } else {
                    Button("Connect") { store.setConnected(true, account) }
                        .disabled(status != .notConnected || store.preferences.accountSharingFolder(with: account) != nil)
                }
            }
        } label: {
            Text("Status line (optional)")
            Text("Also updates after each reply in a terminal.")
        }
        if let other = bridge?.otherCommand, store.preferences.accountSharingFolder(with: account) == nil { note("You already have a status line. LimitBell keeps it: \(other)") }
        if status == .connected, let bridge, ToolSettingsFile(folder: bridge.claudeDirectory).hooksDisabled {
            Text("“disableAllHooks” is on in these Claude Code settings. It also turns off the status line, so no usage arrives.")
                .font(.callout).foregroundStyle(.orange)
        }
    }

    private func newFolderCommand(_ folder: String) -> String {
        account.provider == .claude ? "CLAUDE_CONFIG_DIR=\(folder) claude auth login" : "mkdir -p \(folder) && CODEX_HOME=\(folder) codex login"
    }

    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary) }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.directoryURL = .homeDirectory
        panel.message = "Choose the folder that holds this \(account.provider.title) login."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let problem = account.problem(of: url) {
            // A folder of this kind can still be there from an earlier version.
            let isOldBad = account.folderURL.flatMap(account.problem) != nil
            if isOldBad { store.setFolder(nil, for: account) }
            let alert = NSAlert(), kept = (isOldBad ? nil : account.folder) ?? account.provider.defaultFolder ?? ""
            alert.messageText = "This folder does not work"
            alert.informativeText = "\(problem)\n\nLimitBell keeps \(kept)."
            alert.runModal()
            return
        }
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        store.setFolder(path == account.provider.defaultFolder ? nil : path, for: account)
    }
}

extension ToolSettingsFile.Connection {
    func title(_ tool: TaskTool) -> String {
        switch self {
        case .connected: "Connected"
        case .folderMissing: "Folder not found"
        case .unreadableSettings: "\(tool.settingsFile) is not valid"
        case .notConnected: "Not connected"
        }
    }
}

struct TasksView: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let range = Preferences.taskMinutesRange
        Form {
            Section {
                ForEach(store.taskHooks, id: \.self) { hooks in connection(hooks) }
            } header: {
                Text("LimitBell can tell you when your Claude Code and Codex tasks on this Mac are done, with their agents.")
            } footer: {
                Text("**Connect** adds a few entries (“hooks”) to the file. With them, the tool tells LimitBell when a task starts, stops or waits. LimitBell first saves a copy next to the file. Your other settings and hooks stay. LimitBell saves the name of the project folder, but no prompts and no answers. **Disconnect** removes only these entries.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                choice("When each task finishes", $store.preferences.eachTaskNotice)
                choice("When all tasks are finished", $store.preferences.allTasksNotice)
                LabeledContent {
                    NumberField(name: "Shortest work in minutes", unit: "min", top: range.upperBound, width: 40, value: store.preferences.taskMinutes) {
                        store.preferences.taskMinutes = min(max(store.preferences.taskMinutes + $0, range.lowerBound), range.upperBound)
                    } set: {
                        store.preferences.taskMinutes = $0
                    }
                } label: {
                    Text("Only if the work took at least")
                    Text("With 0, every reply counts.")
                }
                choice("When a task waits for your answer", $store.preferences.waitingNotice)
            } header: {
                Text("Tell me")
            } footer: {
                Text("**Banner:** a silent message that goes away by itself. **Alarm:** a sound and a window with Stop and Snooze.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(!store.hasConnectedTasks)
        }
        .formStyle(.grouped)
        .onAppear { store.refresh() }
    }

    private func choice(_ title: String, _ notice: Binding<TaskNotice>) -> some View {
        Picker(title, selection: notice) { ForEach(TaskNotice.allCases) { Text($0.title).tag($0) } }
            .pickerStyle(.segmented)
            .onChange(of: notice.wrappedValue) { _, new in if new != .off { store.requestPermission() } }
    }

    @ViewBuilder private func connection(_ hooks: TaskHooks) -> some View {
        let status = store.taskStatus[hooks] ?? .notConnected
        let isWaiting = status == .connected && hooks.tool == .codex && !store.state.hasSeenCodexTask
        LabeledContent {
            HStack {
                Text(isWaiting ? "Waiting for the first task" : status.title(hooks.tool))
                if status == .connected {
                    Button("Disconnect") { store.setTasksConnected(false, hooks) }
                } else {
                    Button("Connect") { store.setTasksConnected(true, hooks) }.disabled(status != .notConnected)
                }
            }
            .fixedSize()
        } label: {
            let title = store.preferences.title(hooks)
            Text(title).lineLimit(1).help(title)
            Text((hooks.file.url.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
            if hooks.isUsual { Text("Used by Terminal, and by the \(hooks.tool.app) app with any account") }
        }
        if store.state.missesApp(hooks) {
            Text("LimitBell does not see the tasks in the \(hooks.tool.app) app. If you want messages about them too, click **Connect** here.")
                .font(.callout).foregroundStyle(.orange)
        }
        if isWaiting {
            Text("**One more step:** Codex runs new hooks only after you allow them. Close Codex and open it again. It says that hooks need review. Look at them, and trust the ones from LimitBell. In Terminal, you can also type **/\u{2060}hooks** in Codex.")
                .font(.callout).foregroundStyle(.orange)
        } else if status == .notConnected && hooks.tool == .codex {
            Text("After **Connect**, you also have to allow the hooks in Codex.").font(.callout).foregroundStyle(.secondary)
        }
        if let problem = store.state.taskProblem, problem.hooks == hooks { Text(problem.text).font(.callout).foregroundStyle(.red) }
        if status == .connected && hooks.file.hooksDisabled {
            Text("“disableAllHooks” is on in this file. So Claude Code does not tell LimitBell anything.").font(.callout).foregroundStyle(.orange)
        }
    }
}

struct GeneralView: View {
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let range = Preferences.snoozeRange
        Form {
            Section("Menu bar") {
                Picker("Show", selection: $store.preferences.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Open at login", isOn: Binding { store.state.opensAtLogin } set: { store.openAtLogin($0) })
                if let problem = store.state.loginProblem { Text(problem).foregroundStyle(.red) }
            }
            Section("Alarms") {
                Picker("Sound", selection: $store.preferences.soundName) {
                    ForEach(AlarmSounds.all, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: store.preferences.soundName) { store.previewSound() }
                Toggle(isOn: $store.preferences.ringUntilStopped) {
                    Text("Ring until I stop it")
                    Text("Works only while LimitBell is running.")
                }
                LabeledContent {
                    NumberField(name: "Snooze length in minutes", unit: "min", top: range.upperBound, width: 40, value: store.preferences.snoozeMinutes) {
                        store.preferences.snoozeMinutes = min(max(store.preferences.snoozeMinutes + $0, range.lowerBound), range.upperBound)
                    } set: {
                        // The field is empty or 0 for a moment while the user types.
                        if $0 >= range.lowerBound { store.preferences.snoozeMinutes = $0 }
                    }
                } label: {
                    Text("Snooze length")
                    Text("From \(range.lowerBound) minute to \(range.upperBound / 60) hours.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refresh() }
    }
}
