import SwiftUI

struct PanelView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    /// The alarm whose form is open at the start. Only the snapshots set it.
    var editedAlarm: UUID?
    /// The height of the screen without the menu bar. Only the snapshots set it.
    var screenHeight: CGFloat?
    @State private var expanded: UUID?
    @State private var contentHeight: CGFloat = 300
    @State private var bannersHeight: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            // An alarm or a report can arrive between two ticks.
            let now = max(context.date, store.minute)
            VStack(alignment: .leading, spacing: 0) {
                if !store.ringing.isEmpty {
                    // Never squeezed while the panel still grows. Otherwise the names lose a line, and the buttons move.
                    RingingBanners(alarms: store.ringing).fixedSize(horizontal: false, vertical: true).padding([.horizontal, .top], 14)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { bannersHeight = $0 }
                }
                ScrollViewReader { scroll in ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let copy = store.keptSettings { KeptSettingsMessage(copy: copy) }
                        ForEach(store.missed) { alarm in
                            WaitingRow(kind: .missed, alarm: alarm, icon: "bell.slash.fill", state: "Missed", detail: "Missed: \(Format.moment(alarm.fireDate, now: now))",
                                       button: "OK", hint: "Hide the missed alarm") { store.dismissMissed(alarm) }
                        }
                        ForEach(store.snoozed) { alarm in
                            WaitingRow(kind: .snoozed, alarm: alarm, icon: "zzz", state: "Snoozed", detail: "Rings again at \(Format.moment(alarm.fireDate, now: now)), in \(Format.countdown(to: alarm.fireDate, from: now))",
                                       button: "Cancel", hint: "Cancel snooze") { store.cancelSnooze(alarm) }
                        }
                        ForEach(store.preferences.accounts) { account in
                            AccountCard(account: store.binding(for: account), now: now, isExpanded: isExpanded(account),
                                        isOnlyAccount: store.preferences.accounts.count == 1)
                        }
                        if store.preferences.accounts.isEmpty {
                            Text("Add an account to see its limits.").foregroundStyle(.secondary)
                        }
                        if !store.connectedTools.isEmpty {
                            TasksSection(now: now).padding(.horizontal, 4)
                        }
                        CustomAlarmsSection(now: now, editing: editedAlarm) { scroll.scrollTo($0) }.padding(.horizontal, 4)
                        if store.notifications.isDenied { DeniedHint().padding(.horizontal, 4) }
                    }
                    .padding(14)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
                } }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(contentHeight, scrollLimit))
                Divider()
                footer.padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
        .frame(width: 340)
        .onAppear {
            store.refreshNow()
            Task { await store.notifications.updateStatus(); store.refresh() }
        }
    }

    /// The panel must fit on a small screen. The ringing alarms stay in view, and the part below them scrolls.
    private var scrollLimit: CGFloat {
        let screen = screenHeight ?? NSScreen.main?.visibleFrame.height ?? 800
        return max(min(620, screen - 60 - (store.ringing.isEmpty ? 0 : bannersHeight)), 120)
    }

    private func isExpanded(_ account: Account) -> Binding<Bool> {
        Binding { store.preferences.accounts.count == 1 || expanded == account.id } set: { expanded = $0 ? account.id : nil }
    }

    private var footer: some View {
        HStack {
            Menu {
                ForEach(Provider.allCases) { provider in
                    Button(provider.title) {
                        store.addAccount(provider)
                        showSettings()
                    }
                }
            } label: {
                Label("Add account", systemImage: "plus")
            }
            .menuStyle(.borderlessButton).fixedSize()
            Spacer()
            Group {
                Button("Settings", systemImage: "gearshape", action: showSettings).help("Settings")
                Button("Quit LimitBell", systemImage: "power") { NSApp.terminate(nil) }.help("Quit LimitBell")
            }
            .labelStyle(FooterLabelStyle())
        }
        .buttonStyle(.borderless)
    }

    private func showSettings() {
        NSApp.activate()
        openSettings()
    }
}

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

/// One account: short lines when closed, everything adjustable when open.
private struct AccountCard: View {
    @Environment(AppStore.self) private var store
    @Binding var account: Account
    let now: Date
    @Binding var isExpanded: Bool
    let isOnlyAccount: Bool
    @State private var confirmsRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isOnlyAccount {
                header
            } else {
                Button { isExpanded.toggle() } label: { header.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityHint(isExpanded ? "Hides the details" : "Shows alarms and reset times")
            }
            SourceHint(account: account, now: now)
            ForEach(store.kinds(account)) { kind in
                if isExpanded {
                    LimitSection(account: $account, kind: kind, now: now).padding(.bottom, 6)
                } else {
                    compactRow(kind)
                }
            }
            if isExpanded { bottomRow }
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
    }

    private var header: some View {
        HStack(spacing: 7) {
            Circle().fill(account.provider.color).frame(width: 9, height: 9)
            Text(account.title).font(.headline).lineLimit(1)
            if let plan = store.usage[account.id]?.plan, account.activeSource != nil,
               store.preferences.accountSharingFolder(with: account) == nil {
                Text(plan.capitalized).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if store.isStale(account, now: now), !store.kinds(account).isEmpty {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    .help("Old data").accessibilityLabel("Old data")
            }
            if !isOnlyAccount {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0)).accessibilityHidden(true)
            }
        }
    }

    private func compactRow(_ kind: LimitKind) -> some View {
        let state = store.state(account, kind, now: now)
        let time = state.reset.map { state.hasPassed ? "reset" : Format.countdown(to: $0, from: now) } ?? (state.usedPercentage == nil ? "not set" : "ready")
        return HStack(spacing: 8) {
            Text(kind.shortTitle).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
            if let used = state.usedPercentage {
                ProgressView(value: used, total: 100).tint(usageTint(used)).accessibilityHidden(true)
                Text(Format.percent(used)).frame(width: 40, alignment: .trailing)
            } else {
                Spacer()
            }
            if account[alarm: kind].isEnabled || !account[levels: kind].percentages.isEmpty && store.showsUsageAlarms(account, kind) {
                Image(systemName: "bell.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Alarm on")
            }
            Text(time).foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
        }
        .font(.callout).monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    /// Asks inside the card, because a dialog would close the menu bar panel.
    @ViewBuilder private var bottomRow: some View {
        if confirmsRemoval {
            HStack {
                Text("Remove this account and its alarms?").font(.callout)
                Spacer()
                Button("Cancel") { confirmsRemoval = false }
                Button("Remove", role: .destructive) { store.removeAccount(account) }
            }
            .controlSize(.small)
        } else {
            HStack {
                updated
                Spacer()
                Button("Remove account", systemImage: "trash") { confirmsRemoval = true }
                    .buttonStyle(.borderless).font(.caption)
            }
        }
    }

    @ViewBuilder private var updated: some View {
        if account.activeSource != nil, !store.kinds(account).isEmpty, let usage = store.usage[account.id] {
            let stale = store.isStale(account, now: now)
            let age = Format.countdown(to: now, from: usage.capturedAt)
            Text(stale ? "Old data, updated \(age) ago" : "Updated \(age) ago")
                .font(.caption).foregroundStyle(stale ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
    }
}

private func usageTint(_ used: Double) -> Color {
    switch used {
    case ..<70: .accentColor
    case ..<90: .orange
    default: .red
    }
}

private struct FooterLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon.frame(width: 22, height: 22).contentShape(.rect)
    }
}

/// Every alarm that rings has its own buttons.
private struct RingingBanners: View {
    let alarms: [PlannedAlarm]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(alarms.prefix(ActiveAlarms.mostBanners)) { RingingBanner(alarm: $0, isFirst: $0.id == alarms[0].id) }
            if alarms.count > ActiveAlarms.mostBanners {
                Text(Format.waiting(alarms.count - ActiveAlarms.mostBanners)).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
        }
    }
}

private struct RingingBanner: View {
    @Environment(AppStore.self) private var store
    let alarm: PlannedAlarm
    let isFirst: Bool

    var body: some View {
        HStack {
            Label { AlarmTitle(alarm: alarm, lines: alarm.baseID.hasPrefix("tasks.") ? 3 : 2).help(alarm.title) } icon: { Image(systemName: "bell.and.waves.left.and.right.fill") }
                .fontWeight(.semibold)
            Spacer()
            Button("Snooze \(Format.duration(minutes: store.preferences.snoozeMinutes))") { store.answer(.ringing, alarm) { store.snooze(alarm) } }.fixedSize()
            Button("Stop") { store.answer(.ringing, alarm) { store.stop(alarm) } }
                .buttonStyle(.borderedProminent).fixedSize()
                .keyboardShortcut(isFirst ? .defaultAction : nil)
        }
        .padding(10)
        .background(.orange.opacity(0.2), in: .rect(cornerRadius: 8))
    }
}

/// An alarm that does not ring now: a snoozed one, or one that came too late.
private struct WaitingRow: View {
    @Environment(AppStore.self) private var store
    let kind: AlarmRow.Kind
    let alarm: PlannedAlarm
    let icon: String
    let state: String
    let detail: String
    let button: String
    let hint: String
    let action: () -> Void

    var body: some View {
        HStack {
            Image(systemName: icon).foregroundStyle(.orange).accessibilityLabel(state)
            VStack(alignment: .leading, spacing: 1) {
                AlarmTitle(alarm: alarm, lines: 1).help(alarm.title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(button) { store.answer(kind, alarm, action: action) }.buttonStyle(.link).accessibilityLabel(hint)
        }
        .font(.callout)
        .padding(10)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
    }
}

/// Stays until the user clicks OK, also after a restart.
private struct KeptSettingsMessage: View {
    @Environment(AppStore.self) private var store
    /// The path of the copy; empty when it could not be written to a file.
    let copy: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("LimitBell could not read your settings", systemImage: "exclamationmark.triangle.fill").fontWeight(.semibold)
            Text(copy.isEmpty ? "It started with new settings. Your old accounts and alarms are kept inside the app's preferences."
                 : "It started with new settings. Your old accounts and alarms are kept in a copy.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                if FileManager.default.fileExists(atPath: copy) {
                    Button("Show the copy") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: copy)]) }
                }
                Button("OK") { store.dismissKeptSettings() }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.2), in: .rect(cornerRadius: 8))
    }
}

/// How many tasks of Claude Code and Codex run, and the last ones that are done.
private struct TasksSection: View {
    @Environment(AppStore.self) private var store
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(TaskWatch.text(running: store.runningTasks, connected: store.connectedTools), systemImage: "checklist").font(.callout)
            ForEach(store.finishedTasks) { task in
                HStack(spacing: 6) {
                    Image(systemName: task.hasFailed ? "exclamationmark.triangle.fill" : "checkmark").frame(width: 18)
                        .foregroundStyle(task.hasFailed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .accessibilityLabel(task.hasFailed ? "Stopped with an error" : "Finished")
                    Text(task.name.isEmpty ? "Unknown project" : task.name).lineLimit(1).truncationMode(.middle).help(task.name)
                    if store.connectedTools.count > 1 { Text(task.tool.name).foregroundStyle(.tertiary).fixedSize() }
                    Spacer()
                    Text(Format.moment(task.date, now: now)).monospacedDigit().fixedSize()
                }
                .font(.caption)
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// Tells what is missing while an account has no numbers yet, or why its source failed.
private struct SourceHint: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    let account: Account
    let now: Date

    var body: some View {
        if account.limits == .noLimits {
            text("No limits on this plan.").foregroundStyle(.secondary)
        } else if let owner = store.preferences.accountSharingFolder(with: account) {
            VStack(alignment: .leading, spacing: 8) {
                text("This account has no login of its own yet. It would only repeat the numbers of “\(owner.title)”.").foregroundStyle(.secondary)
                HStack {
                    Button("Set up login…") {
                        store.selectedAccount = account.id
                        NSApp.activate()
                        openSettings()
                    }
                    Button("Plan has no limits") { store.binding(for: account).wrappedValue.limits = .noLimits }
                }
                .controlSize(.small)
            }
        } else if account.activeSource != nil, let problem = store.problems[account.id] {
            text(problem).foregroundStyle(.orange)
            // A limit that had numbers before has no "Adjust".
            if store.usage[account.id]?.isOlderThanADay(now) == true {
                text("If this stays, you can set the times yourself. First turn off “Read usage automatically” in Settings > Accounts.")
                    .foregroundStyle(.secondary)
            }
        } else if store.usage[account.id] == nil {
            switch account.activeSource {
            case .claudeTool: text("Asking Claude Code…").foregroundStyle(.secondary)
            case .codexTool: text("Asking Codex…").foregroundStyle(.secondary)
            case nil: EmptyView()
            }
        } else if store.kinds(account).isEmpty {
            text("This plan reports no limits.").foregroundStyle(.secondary)
        }
    }

    private func text(_ string: String) -> some View {
        Text(string).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

private struct DeniedHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Notifications are off. Alarms open a LimitBell window instead, and only while LimitBell is running.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link("Notification settings", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                .font(.callout)
        }
    }
}

private struct LimitSection: View {
    @Environment(AppStore.self) private var store
    @Binding var account: Account
    let kind: LimitKind
    let now: Date
    @State private var isAdjusting = false
    @State private var isCustomAlarm = false
    private static let presets = [0, 5, 10, 15, 30, 60]

    var body: some View {
        let state = store.state(account, kind, now: now), canAdjust = store.canAdjust(account, kind)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(kind.title).fontWeight(.medium)
                Spacer()
                if let used = state.usedPercentage {
                    Text(Format.percent(used)).fontWeight(.semibold).monospacedDigit()
                        .accessibilityLabel("\(Format.percent(used)) used")
                }
            }
            if let used = state.usedPercentage {
                ProgressView(value: used, total: 100).tint(usageTint(used)).accessibilityHidden(true)
            }
            HStack {
                Text(resetText(state)).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if canAdjust {
                    Button(isAdjusting ? "Done" : "Adjust") { isAdjusting.toggle() }
                        .buttonStyle(.link).font(.callout)
                        .accessibilityLabel("Adjust \(kind.title) reset time")
                }
            }
            // The first numbers can arrive while the box is open.
            .onChange(of: canAdjust) { isAdjusting = false }
            if isAdjusting && canAdjust { ManualEditor(account: $account, kind: kind, reported: store.usage[account.id]?[kind]?.resetsAt) }
            alarmRow($account[alarm: kind])
            if showsCustomAlarm {
                HStack {
                    DurationField(kind: kind, minutes: $account[alarm: kind].minutesBefore)
                    Text("before").foregroundStyle(.secondary).fixedSize()
                }
                .font(.callout).controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if account[alarm: kind].isEnabled && state.reset == nil {
                Text(state.usedPercentage == nil
                     ? "This alarm cannot ring yet, because the reset time is not known." + (canAdjust ? " Click Adjust to set it." : "")
                     : "The alarm is ready. It gets its time when the next window starts.")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if isTooLate(state) {
                Text("That time has passed for this reset. The alarm waits for the next one.")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if store.showsUsageAlarms(account, kind) {
                UsageLevelsEditor(levels: $account[levels: kind], kind: kind, used: state.usedPercentage.map { Int($0.rounded()) } ?? 0,
                                  reached: store.reached(account, kind, now: now), spent: store.spentLevels(account, kind, now: now))
            }
        }
    }

    private var showsCustomAlarm: Bool {
        let alarm = account[alarm: kind]
        return alarm.isEnabled && (isCustomAlarm || !Self.presets.contains(alarm.minutesBefore))
    }

    private func isTooLate(_ state: LimitState) -> Bool {
        let alarm = account[alarm: kind]
        guard alarm.isEnabled, alarm.minutesBefore > 0, let reset = state.reset, reset > now else { return false }
        return reset.addingTimeInterval(Double(-alarm.minutesBefore * 60)) <= now
    }

    /// -1 stands for "Custom".
    private func choice(_ alarm: Binding<ResetAlarm>) -> Binding<Int> {
        Binding {
            isCustomAlarm || !Self.presets.contains(alarm.wrappedValue.minutesBefore) ? -1 : alarm.wrappedValue.minutesBefore
        } set: { new in
            isCustomAlarm = new == -1
            if new >= 0 { alarm.wrappedValue.minutesBefore = new }
        }
    }

    private func alarmRow(_ alarm: Binding<ResetAlarm>) -> some View {
        HStack {
            Toggle("Reset alarm", isOn: alarm.isEnabled)
                .toggleStyle(.switch).controlSize(.mini)
                .onChange(of: alarm.wrappedValue.isEnabled) { _, on in if on { store.notifications.requestPermission() } }
            Spacer()
            Picker("When", selection: choice(alarm)) {
                Text("At the reset").tag(0)
                ForEach(Self.presets.dropFirst(), id: \.self) { Text("\($0) min before").tag($0) }
                Divider()
                Text("Custom").tag(-1)
            }
            .labelsHidden().fixedSize().controlSize(.small)
            .disabled(!alarm.wrappedValue.isEnabled)
        }
        .font(.callout)
    }

    private func resetText(_ state: LimitState) -> String {
        guard let reset = state.reset else { return state.usedPercentage == nil ? "Reset time not set" : "Starts with your next message" }
        let moment = Format.moment(reset, now: now)
        if state.hasPassed { return "Reset \(moment)" }
        return "Resets \(moment), in \(Format.countdown(to: reset, from: now))" + (state.isManual ? " (set by you)" : "")
    }
}

/// The percentages at which an alarm rings. One line while there are none, and three in a row otherwise.
private struct UsageLevelsEditor: View {
    @Environment(AppStore.self) private var store
    @Binding var levels: UsageLevels
    let kind: LimitKind
    let used: Int
    /// The highest number of this period.
    let reached: Int
    /// The levels that ring no more in this period.
    let spent: [Int]
    /// The number that the user is typing, and the level that it will replace. Until it is complete, it does not count.
    @State private var typed: (level: Int, number: Int)?
    /// The level that was just added, until the cursor has left its field.
    @State private var added: Int?
    /// A level keeps its field when it gets another number, also if the order changes. So the cursor stays in the field that the user clicked.
    @State private var fields: [Int: AnyHashable] = [:]

    var body: some View {
        let numbers = levels.percentages
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Usage alarms")
                Spacer()
                Button("Add", action: add)
                    .buttonStyle(.link).disabled(numbers.count == UsageLevels.most)
                    .accessibilityLabel("Add \(kind.title) usage alarm")
            }
            if !numbers.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 6) {
                    ForEach(numbers.map { Level(id: fields[$0] ?? AnyHashable($0), number: $0) }) { field($0.number) }
                }
                .controlSize(.small)
            }
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.callout)
        // The panel can close, or the card can fold, while a number is being typed.
        .onDisappear { finish() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in finish() }
    }

    private struct Level: Identifiable {
        let id: AnyHashable
        let number: Int
    }

    private func field(_ level: Int) -> some View {
        HStack(spacing: 3) {
            NumberField(name: "\(kind.title) usage alarm", unit: "%", top: UsageLevels.range.upperBound,
                        value: typed?.level == level ? typed!.number : level, step: { step(level, by: $0) },
                        set: { typed = (level, $0) }, finish: { finish() }, takesFocus: added == level)
            Button("Remove \(level)%", systemImage: "xmark.circle.fill") { remove(level) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove \(level)%")
        }
    }

    private var hint: String? {
        let waiting = spent.filter { $0 != typed?.level }
        guard !waiting.isEmpty else { return nil }
        let list = waiting.map { "\($0)%" }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return waiting.count == 1 ? "\(list) is already reached. It rings in the next period." : "\(list) are already reached. They ring in the next period."
    }

    /// Takes over what the user has typed, and then makes the change to `level`, which can have a new number by then.
    /// A typed number that is not possible, or already there, gives way to the old one.
    /// All in one step, because `levels` still has the old value when it is read again during a key press.
    private func finish(_ level: Int = 0, then change: (inout UsageLevels, Int) -> Void = { _, _ in }) {
        var new = levels, level = level
        if let typed, new.replacing(typed.level, with: typed.number) != new {
            replace(typed.level, with: typed.number, in: &new)
            if typed.level == level { level = typed.number }
        }
        (typed, added) = (nil, nil)
        change(&new, level)
        if new != levels { levels = new }
    }

    private func replace(_ level: Int, with number: Int, in levels: inout UsageLevels) {
        let new = levels.replacing(level, with: number)
        guard new != levels else { return }
        (fields[number], fields[level]) = (fields[level] ?? AnyHashable(level), AnyHashable(UUID()))
        levels = new
    }

    private func step(_ level: Int, by change: Int) { finish(level) { replace($1, with: $1 + change, in: &$0) } }

    private func remove(_ level: Int) { finish(level) { levels, level in levels = UsageLevels(levels.percentages.filter { $0 != level }) } }

    private func add() {
        var suggestion: Int?
        finish { levels, _ in
            suggestion = levels.suggestion(above: max(used, reached))
            levels = UsageLevels(levels.percentages + [suggestion].compactMap(\.self))
        }
        guard let suggestion else { return }
        added = suggestion
        store.notifications.requestPermission()
    }
}

struct ManualEditor: View {
    @Binding var account: Account
    let kind: LimitKind
    let reported: Date?
    @State private var minutesLeft = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Set the reset time myself", isOn: enabled)
            if account.manual.isEnabled(kind) {
                HStack {
                    if kind == .weekly {
                        Picker("Day", selection: $account.manual.weekday) {
                            ForEach(orderedWeekdays, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                        .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                }
                Text("Or enter the time left:").foregroundStyle(.secondary)
                HStack {
                    DurationField(kind: kind, minutes: $minutesLeft)
                    Button("Set") {
                        account.manual.setReset(kind, minutesFromNow: minutesLeft, now: .now, calendar: .current)
                    }
                    .disabled(minutesLeft == 0)
                }
            }
        }
        .onAppear {
            let now = Date()
            let reset = account.manual.reset(kind, now: now, calendar: .current) ?? reported
            let left = reset.map { Int($0.timeIntervalSince(now) / 60) } ?? 0
            minutesLeft = left > 0 ? left : kind == .fiveHour ? 300 : 7 * 1440
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private var orderedWeekdays: [Int] {
        (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 }
    }

    /// Starts from the reported reset time, so that the user only corrects it.
    private var enabled: Binding<Bool> {
        Binding {
            account.manual.isEnabled(kind)
        } set: { on in
            let now = Date(), calendar = Calendar.current
            var manual = account.manual
            if kind == .fiveHour {
                manual.fiveHourEnabled = on
                if on && manual.fiveHourReset <= now {
                    manual.fiveHourReset = reported.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(5 * 3600)
                }
            } else {
                manual.weeklyEnabled = on
                if on, let reported {
                    let parts = calendar.dateComponents([.weekday, .hour, .minute], from: reported)
                    (manual.weekday, manual.hour, manual.minute) = (parts.weekday!, parts.hour!, parts.minute!)
                }
            }
            account.manual = manual
        }
    }

    private var time: Binding<Date> {
        Binding {
            let manual = account.manual
            return kind == .fiveHour ? manual.fiveHourReset
                : Calendar.current.date(bySettingHour: manual.hour, minute: manual.minute, second: 0, of: .now) ?? .now
        } set: { new in
            if kind == .fiveHour {
                account.manual.fiveHourReset = ManualTimes.nextOccurrence(ofTimeIn: new, after: .now, calendar: .current)
            } else {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
                var manual = account.manual
                (manual.hour, manual.minute) = (parts.hour!, parts.minute!)
                account.manual = manual
            }
        }
    }
}

private struct CustomAlarmsSection: View {
    @Environment(AppStore.self) private var store
    private static let noteField = "description"
    let now: Date
    /// Scrolls the panel until the whole view with this id is in view, and not at all if it is.
    let show: (String) -> Void
    @State private var editing: UUID?
    @FocusState private var isTypingNote: Bool

    init(now: Date, editing: UUID?, show: @escaping (String) -> Void) {
        (self.now, self.show) = (now, show)
        _editing = State(initialValue: editing)
    }

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("My alarms").font(.headline)
                Spacer()
                Button("Add alarm", systemImage: "plus", action: add)
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Add alarm")
            }
            ForEach($store.preferences.customAlarms) { $alarm in
                row($alarm)
                if editing == alarm.id { editor($alarm) }
            }
        }
    }

    private func row(_ alarm: Binding<CustomAlarm>) -> some View {
        let value = alarm.wrappedValue
        let next = value.nextFire(after: now, calendar: .current)
        return HStack {
            Toggle("Enabled", isOn: Binding { value.isEnabled } set: { on in
                // A one-time alarm in the past would switch itself off again: move it to the next such time.
                if on && value.repeats == .never && value.date <= .now {
                    alarm.wrappedValue.date = ManualTimes.nextOccurrence(ofTimeIn: value.date, after: .now, calendar: .current)
                }
                alarm.wrappedValue.isEnabled = on
            })
            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            VStack(alignment: .leading, spacing: 1) {
                Text(value.label.isEmpty ? "Alarm" : value.label).lineLimit(1)
                Text((next.map { "\(Format.moment($0, now: now)), in \(Format.countdown(to: $0, from: now))" } ?? "Off")
                     + (value.repeats == .never ? "" : " · \(value.repeats.title)"))
                    .font(.caption).foregroundStyle(.secondary)
                // Not while the form is open: the row would grow with the first letter, and the form would jump.
                if editing != value.id, let note = value.noteText {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(note)
                }
            }
            Spacer()
            Button(editing == value.id ? "Done" : "Edit") { editing = editing == value.id ? nil : value.id }
                .buttonStyle(.link)
        }
        .font(.callout)
    }

    private func editor(_ alarm: Binding<CustomAlarm>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: alarm.label).textFieldStyle(.roundedBorder)
            TextField("Description (optional)", text: Binding { alarm.wrappedValue.note ?? "" } set: { alarm.wrappedValue.note = $0.isEmpty ? nil : $0 }, axis: .vertical)
                .lineLimit(1...4).textFieldStyle(.roundedBorder)
                // The field can be at the lower edge of the panel, and grow out of view while the user types.
                .id(Self.noteField).focused($isTypingNote)
                .onChange(of: alarm.wrappedValue.note) { if isTypingNote { show(Self.noteField) } }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in if isTypingNote { show(Self.noteField) } }
                // Return and Enter.
                .onKeyPress(keys: [.return, KeyEquivalent("\u{3}")]) { _ in addLine() }
            DatePicker("Time", selection: alarm.date, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden().datePickerStyle(.stepperField).fixedSize()
                .onChange(of: alarm.wrappedValue.date) { _, date in if date > .now { alarm.wrappedValue.isEnabled = true } }
            HStack {
                Picker("Repeat", selection: alarm.repeats) {
                    ForEach(CustomAlarm.Repeat.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                Spacer()
                Button("Delete", role: .destructive) {
                    let id = alarm.wrappedValue.id
                    editing = nil
                    store.preferences.customAlarms.removeAll { $0.id == id }
                }
            }
        }
        .font(.callout)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    /// Adds a line at the cursor. By itself, the field would select all its text, and the next key would replace it.
    private func addLine() -> KeyPress.Result {
        let window = NSApp.currentEvent?.window ?? NSApp.keyWindow
        // While an input method builds a word, the key only finishes that word.
        guard let text = window?.firstResponder as? NSTextView, !text.hasMarkedText() else { return .ignored }
        text.insertNewlineIgnoringFieldEditor(nil)
        return .handled
    }

    private func add() {
        let calendar = Calendar.current
        let nextHour = calendar.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
        let alarm = CustomAlarm(date: nextHour ?? .now.addingTimeInterval(3600))
        store.preferences.customAlarms.append(alarm)
        editing = alarm.id
        store.notifications.requestPermission()
    }
}
