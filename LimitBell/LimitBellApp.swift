import AppKit

/// LimitBell runs all day, so it uses only AppKit, which needs much less memory than SwiftUI. Only the settings window uses SwiftUI.
/// It is a program of its own, `LimitBellSettings`, and runs only while that window is open.
@main final class LimitBellApp: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared, delegate = LimitBellApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    #if DEBUG
    let store = UserDefaults.standard.string(forKey: "snapshots") == nil ? AppStore() : Snapshots.emptyStore()
    #else
    let store = AppStore()
    #endif
    private(set) lazy var settings = SettingsWindow(store)
    private(set) var menuBarItem: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if DebugModes.run(store) { return }
        #endif
        store.notifications.activate()
        store.start()
        menuBarItem = MenuBarItem(store) { [settings] in settings.open() }
    }

    func applicationWillTerminate(_ notification: Notification) { store.endSignIn() }

    /// The user has opened LimitBell again in the Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { false }
}
