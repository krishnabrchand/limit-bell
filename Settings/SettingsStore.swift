import Foundation
import Observation

/// What the settings window shows, as LimitBell has sent it. A change shows here at once, and goes to LimitBell, which saves it.
@Observable final class SettingsStore {
    private(set) var state = SettingsState(dataDirectory: URL(filePath: "/"))
    @ObservationIgnored var send: (SettingsChange) -> Void = { _ in }
    /// LimitBell wants another page, for example because the user has added an account in the panel.
    @ObservationIgnored var onPage: (Int) -> Void = { _ in }
    @ObservationIgnored private var sent = 0

    func receive(_ new: SettingsState) {
        var new = new
        // LimitBell does not know the newest changes yet, for example the last letters of a name.
        if new.answered < sent { (new.preferences, new.selectedAccount, new.page) = (state.preferences, state.selectedAccount, state.page) }
        let isOtherPage = new.page != state.page
        if new != state { state = new }
        if isOtherPage { onPage(new.page) }
    }

    private func tell(_ change: SettingsChange) {
        sent += 1
        var change = change
        change.number = sent
        send(change)
    }

    var preferences: Preferences {
        get { state.preferences }
        set {
            guard newValue != state.preferences else { return }
            state.preferences = newValue
            tell(SettingsChange(kind: .preferences, preferences: newValue))
        }
    }
    var selectedAccount: UUID? {
        get { state.selectedAccount }
        set {
            guard newValue != state.selectedAccount else { return }
            state.selectedAccount = newValue
            tell(SettingsChange(kind: .select, account: newValue))
        }
    }
    func show(page: Int) {
        guard page != state.page else { return }
        state.page = page
        tell(SettingsChange(kind: .page, page: page))
    }
    func change(_ account: Account, _ body: (inout Account) -> Void) {
        guard let i = preferences.accounts.firstIndex(where: { $0.id == account.id }) else { return }
        body(&preferences.accounts[i])
    }

    func hasUsage(_ account: Account) -> Bool { state.withUsage.contains(account.id) }
    var problems: [UUID: String] { state.problems }
    var bridgeStatus: [UUID: ToolSettingsFile.Connection] { state.bridgeStatus }
    func bridge(for account: Account) -> StatusLineBridge? { account.bridge(state.dataDirectory) }
    var taskHooks: [TaskHooks] { preferences.taskHooks(state.dataDirectory) }
    var taskStatus: [TaskHooks: ToolSettingsFile.Connection] { state.taskStatus }
    var hasConnectedTasks: Bool { state.taskStatus.values.contains(.connected) }

    func addAccount(_ provider: Provider) { tell(SettingsChange(kind: .add, provider: provider)) }
    func removeAccount(_ account: Account) { tell(SettingsChange(kind: .remove, account: account.id)) }
    func setFolder(_ folder: String?, for account: Account) { tell(SettingsChange(kind: .setFolder, account: account.id, folder: folder)) }
    func clearUsage(_ account: Account) { tell(SettingsChange(kind: .clearUsage, account: account.id)) }
    /// `replaces`: the user knows that the account in this folder goes.
    func signIn(_ account: Account, replaces: Bool = false) { tell(SettingsChange(kind: .signIn, account: account.id, isOn: replaces)) }
    func cancelSignIn() { tell(SettingsChange(kind: .cancelSignIn)) }
    func copyLink() { tell(SettingsChange(kind: .copyLink)) }
    func setConnected(_ connect: Bool, _ account: Account) { tell(SettingsChange(kind: .connect, account: account.id, isOn: connect)) }
    func setTasksConnected(_ connect: Bool, _ hooks: TaskHooks) { tell(SettingsChange(kind: .connectTasks, isOn: connect, hooks: hooks)) }
    func openAtLogin(_ on: Bool) { tell(SettingsChange(kind: .openAtLogin, isOn: on)) }
    func requestPermission() { tell(SettingsChange(kind: .requestPermission)) }
    func previewSound() { tell(SettingsChange(kind: .previewSound)) }
    /// The files of the tools can have changed.
    func refresh() { tell(SettingsChange(kind: .refresh)) }
    func quit() { tell(SettingsChange(kind: .quit)) }
}
