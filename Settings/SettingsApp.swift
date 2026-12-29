import AppKit
import SwiftUI

/// The settings window of LimitBell. LimitBell starts this program when the user opens the window, and it ends with the window.
@main final class SettingsApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared, delegate = SettingsApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let store = SettingsStore()
    private var line: MessageLine?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = menu
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(textUndone), name: name, object: nil)
        }
        let line = MessageLine(input: .standardInput, output: .standardOutput) { [weak self] message in
            guard let self, let state = try? JSONDecoder().decode(SettingsState.self, from: message) else { return }
            let isNew = state.openings != store.state.openings
            store.receive(state)
            #if DEBUG
            if isNew, SettingsCheck.page != nil { return DispatchQueue.main.async { SettingsCheck.run(self.store) } }
            #endif
            if isNew { open() }
        } onEnd: { exit(0) }
        store.send = { line.send($0) }
        self.line = line
    }

    private func open() {
        if window == nil {
            // One tab for each part, as in the settings of other apps.
            let tabs = Tabs()
            tabs.tabStyle = .toolbar
            let pages: [(String, String, AnyView)] = [("Accounts", "person.2", AnyView(AccountsView())), ("Tasks", "checklist", AnyView(TasksView())), ("General", "gearshape", AnyView(GeneralView()))]
            for (title, symbol, page) in pages {
                let item = NSTabViewItem(viewController: NSHostingController(rootView: page.environment(store).frame(width: 660, height: 500)))
                (item.label, item.image) = (title, NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
                item.viewController?.title = title
                tabs.addTabViewItem(item)
            }
            let window = NSWindow(contentViewController: tabs)
            (window.styleMask, window.toolbarStyle, window.isReleasedWhenClosed) = ([.titled, .closable], .preference, false)
            window.delegate = self
            window.setContentSize(NSSize(width: 660, height: 500))
            // The name that earlier versions used, so the window opens where the user has left it.
            if !window.setFrameUsingName("com_apple_SwiftUI_Settings_window") { window.center() }
            window.setFrameAutosaveName("com_apple_SwiftUI_Settings_window")
            tabs.selectedTabViewItemIndex = store.state.page
            tabs.onPage = { [store] in store.show(page: $0) }
            store.onPage = { tabs.selectedTabViewItemIndex = $0 }
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Undo and redo change the text in a field without telling SwiftUI, and the other text would stay saved.
    @objc private func textUndone(_ notification: Notification) {
        guard let text = window?.firstResponder as? NSTextView, text.undoManager === notification.object as? UndoManager else { return }
        text.didChangeText()
    }

    func windowWillClose(_ notification: Notification) {
        // A field that still has the cursor takes over its text first.
        window?.makeFirstResponder(nil)
        exit(0)
    }

    /// The user quits LimitBell, not only this window.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.quit()
        return .terminateNow
    }

    /// For the keys. An app without a Dock icon does not show its menus.
    private var menu: NSMenu {
        func menu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.addItem(menu("LimitBell", [("Hide LimitBell", #selector(NSApplication.hide), "h"), ("Quit LimitBell", #selector(NSApplication.terminate), "q")]))
        main.addItem(menu("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                   ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a")]))
        main.addItem(menu("Window", [("Close", #selector(NSWindow.performClose), "w")]))
        return main
    }

    /// The window has the title of the tab.
    private final class Tabs: NSTabViewController {
        var onPage: (Int) -> Void = { _ in }
        override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
            super.tabView(tabView, didSelect: tabViewItem)
            view.window?.title = tabViewItem?.label ?? "Settings"
            onPage(selectedTabViewItemIndex)
        }
        override func viewWillAppear() {
            super.viewWillAppear()
            view.window?.title = tabViewItems[selectedTabViewItemIndex].label
        }
    }
}
