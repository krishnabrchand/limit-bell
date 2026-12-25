import SwiftUI

@main struct LimitBellApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            PanelView().environment(delegate.store)
        } label: {
            MenuBarLabel(store: delegate.store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environment(delegate.store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    #if DEBUG
    let store = UserDefaults.standard.string(forKey: "snapshots") == nil ? AppStore() : Snapshots.emptyStore()
    #else
    let store = AppStore()
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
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
            return
        }
        if let file = UserDefaults.standard.string(forKey: "notificationCheck") {
            store.notifications.activate()
            store.notifications.requestPermission()
            RunLoop.main.run(until: .now + 12)
            let n = store.notifications
            try? Data("authorized: \(n.isAuthorized), denied: \(n.isDenied), error: \(n.requestError ?? "none")\n".utf8).write(to: URL(filePath: file))
            exit(0)
        }
        #endif
        store.notifications.activate()
        store.start()
    }
}

private struct MenuBarLabel: View {
    let store: AppStore

    var body: some View {
        if let alarm = store.ringing {
            Image(systemName: "bell.and.waves.left.and.right.fill")
            Text(alarm.title)
        } else {
            Image(systemName: "bell.badge").accessibilityLabel("LimitBell")
            if let text = store.menuBarText { Text(text).monospacedDigit() }
        }
    }
}
