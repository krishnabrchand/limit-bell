import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var tab = "accounts"

    var body: some View {
        TabView(selection: $tab) {
            AccountsView().tabItem { Label("Accounts", systemImage: "person.2") }.tag("accounts")
            GeneralView().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
        }
        .frame(width: 660, height: 500)
        .onChange(of: store.selectedAccount) { tab = "accounts" }
    }
}

struct AccountsView: View {
    @Environment(AppStore.self) private var store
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
                AccountDetail(account: store.binding(for: account)) { removing = account }
                    .id(account.id)
            } else {
                ContentUnavailableView("No account selected", systemImage: "person.crop.circle")
            }
        }
        .onAppear {
            store.refreshBridgeStatus()
            if selected == nil { store.selectedAccount = store.preferences.accounts.first?.id }
        }
        .confirmationDialog("Remove \(removing?.title ?? "account")?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { account in
            Button("Remove", role: .destructive) { store.removeAccount(account) }
        } message: { account in
            Text("LimitBell forgets its times and alarms. Your account at \(account.provider.title) does not change.")
        }
    }

    private var selected: Account? { store.preferences.accounts.first { $0.id == store.selectedAccount } }
}

struct AccountDetail: View {
    @Environment(AppStore.self) private var store
    @Binding var account: Account
    let onRemove: () -> Void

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
        case .claude: "From the Claude Code tool on this Mac, every 10 minutes, or every 5 while a usage alarm can ring. It uses no tokens."
        case .codex: "From the Codex tool on this Mac, every 10 minutes, or every 5 while a usage alarm can ring."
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
        if let other = store.preferences.accountSharingFolder(with: account) {
            Text("“\(other.title)” already uses this login. To add another one, run this in a terminal and sign in with the other account, then choose the new folder here:")
                .font(.callout).foregroundStyle(.orange)
            Text(newFolderCommand).font(.callout.monospaced()).textSelection(.enabled)
        }
        if account.provider == .claude { claudeConnection }
        if let problem = store.problems[account.id] { Text(problem).font(.callout).foregroundStyle(.red) }
        Button("Clear saved usage") {
            store.clearUsage(account)
            store.refresh()
        }
        .disabled(store.usage[account.id] == nil)
        .help("Use this after you sign in with another login in the same folder.")
    }

    @ViewBuilder private var claudeConnection: some View {
        let status = store.bridgeStatus[account.id]
        let bridge = store.bridge(for: account)
        LabeledContent {
            HStack {
                Text(statusText(status))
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
        if status == .connected && bridge?.hooksDisabled == true {
            Text("“disableAllHooks” is on in these Claude Code settings. It also turns off the status line, so no usage arrives.")
                .font(.callout).foregroundStyle(.orange)
        }
    }

    private var newFolderCommand: String {
        account.provider == .claude ? "CLAUDE_CONFIG_DIR=~/.claude-work claude"
            : "mkdir -p ~/.codex-work && CODEX_HOME=~/.codex-work codex login"
    }

    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary) }

    private func statusText(_ status: StatusLineBridge.Status?) -> String {
        switch status {
        case .connected: "Connected"
        case .claudeCodeMissing: "Folder not found"
        case .unreadableSettings: "settings.json is not valid"
        case .notConnected, nil: "Not connected"
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.directoryURL = .homeDirectory
        panel.message = "Choose the folder that holds this \(account.provider.title) login."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let problem = Account.folderProblem(url) {
            let alert = NSAlert()
            alert.messageText = "This folder does not work"
            alert.informativeText = problem
            alert.runModal()
            return
        }
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        store.setFolder(path == account.provider.defaultFolder ? nil : path, for: account)
    }
}

struct GeneralView: View {
    @Environment(AppStore.self) private var store
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        @Bindable var store = store
        let range = Preferences.snoozeRange
        Form {
            Section("Menu bar") {
                Picker("Show", selection: $store.preferences.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setLogin))
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section("Alarms") {
                Picker("Sound", selection: $store.preferences.soundName) {
                    ForEach(Ringer.sounds, id: \.self) { Text($0).tag($0) }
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
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        if on && SMAppService.mainApp.status == .requiresApproval {
            loginError = "Allow LimitBell in System Settings > General > Login Items."
        }
    }
}
