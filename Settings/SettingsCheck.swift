#if DEBUG
import SwiftUI

/// Draws one page of the settings into a file: `-page <accounts|tasks|general|typing> -file <path>`. LimitBell starts it while it draws its own pictures.
/// The numbers come from LimitBell as usual, so this also checks the link between the two programs.
enum SettingsCheck {
    /// Nil in normal use.
    static let page = UserDefaults.standard.string(forKey: "page")

    /// When the first state has arrived.
    static func run(_ store: SettingsStore) {
        let file = URL(filePath: UserDefaults.standard.string(forKey: "file") ?? "/dev/null")
        func open(_ page: some View, height: Double = 500) -> (NSView, NSWindow) {
            let size = NSSize(width: 660, height: height), host = NSHostingView(rootView: page.environment(store).frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
            return (host, CheckTools.open(host, size))
        }
        func draw(_ page: some View, height: Double = 500) {
            let host = open(page, height: height).0
            RunLoop.main.run(until: .now + 1.1)
            CheckTools.save(host, file)
        }
        switch page {
        case "accounts": draw(AccountsView())
        // All of it, because the user can scroll and a picture cannot.
        case "accounts-all": draw(AccountsView(), height: 900)
        case "tasks": draw(TasksView(), height: 900)
        case "general": draw(GeneralView())
        default:
            let (host, window) = open(GeneralView())
            try? Data(typeSnoozeLength(host, window) { store.preferences.snoozeMinutes }.utf8).write(to: file)
        }
        // The last changes are still on their way.
        CheckTools.wait()
        exit(0)
    }

    /// The length must stay between 1 minute and 5 hours, also while the field is empty for a moment.
    private static func typeSnoozeLength(_ host: NSView, _ window: NSWindow, saved: () -> Int) -> String {
        RunLoop.main.run(until: .now + 0.4)
        guard let field = CheckTools.all(NSTextField.self, in: host).first(where: { $0.isEditable }) else { return "snooze length: WRONG, no field" }
        window.makeFirstResponder(field); CheckTools.wait()
        var steps: [String] = []
        func expect(_ name: String, _ minutes: Int) { steps.append("\(name) \(saved() == minutes ? "ok" : "WRONG (\(saved()))")") }
        func key(_ characters: String, _ code: UInt16) { CheckTools.press(characters, code, in: window); CheckTools.wait() }
        func clear() { (window.firstResponder as? NSText)?.selectAll(nil); key("\u{7F}", 51) }
        expect("opens with 10", 10)
        clear(); expect("empty field keeps it", 10)
        key("0", 29); expect("type 0 keeps it", 10)
        key("5", 23); expect("type 5", 5)
        clear(); key("9", 25); key("0", 29); expect("type 90", 90)
        key("0", 29); expect("type 900, limited to 300", 300)
        key("\u{F700}", 126); expect("arrow up stays at 300", 300)
        clear(); key("1", 18); key("\u{F701}", 125); expect("arrow down stays at 1", 1)
        key("\u{F700}", 126); expect("arrow up", 2)
        return "snooze length: " + steps.joined(separator: ", ")
    }
}
#endif
