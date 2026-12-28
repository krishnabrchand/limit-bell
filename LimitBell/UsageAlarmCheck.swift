#if DEBUG
import SwiftUI
import Vision

/// Draws the usage alarms, and checks them in a whole app: from a report to the window, the panel and the saved data.
/// Like the other pictures, with sample data and with its own preferences and folders.
extension Snapshots {
    static func usageAlarms(to folder: URL) -> String {
        let name = root.appending(path: "usage").path
        let defaults = UserDefaults(suiteName: name)!
        func start() -> AppStore {
            let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "usage-data"))
            store.notifications.isSchedulingEnabled = false
            store.areToolsEnabled = false
            store.refresh()
            return store
        }
        var preferences = Preferences()
        preferences.accounts[0].name = "Side project"
        preferences.accounts[0].folder = root.appending(path: "usage-login").path
        preferences.ringUntilStopped = true
        defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences")
        let store = start()
        let id = preferences.accounts[0].id
        let reset = Date(timeIntervalSinceNow: 7830), week = Date(timeIntervalSinceNow: 280000)
        func read(_ store: AppStore, _ used: Double, _ weekly: Double = 41, age: TimeInterval = 0, reset: Date? = reset) {
            store.setSampleUsage(UsageSnapshot(capturedAt: Date(timeIntervalSinceNow: -age), fiveHour: UsageWindow(usedPercentage: used, resetsAt: reset),
                                               weekly: UsageWindow(usedPercentage: weekly, resetsAt: week)), id)
            store.refresh()
        }
        func levels() -> [Int] { store.preferences.accounts[0][levels: .fiveHour].percentages }
        func set(_ levels: [Int], _ kind: LimitKind = .fiveHour) { store.preferences.accounts[0][levels: kind] = UsageLevels(levels) }
        func picture(_ name: String) { capture(PanelView().environment(store), folder.appending(path: "\(name).png")) }
        var steps: [String] = []
        func expect(_ name: String, _ isRight: Bool, _ detail: String = "") { steps.append("\(name) " + (isRight ? "ok" : "WRONG \(detail)")) }
        func rings(_ store: AppStore, _ titles: String...) -> Bool {
            store.ringing.map(\.title) == titles && (store.alarmWindow.contentView != nil) == !titles.isEmpty
        }

        /// The user must see the percentage. So this reads the text in the finished picture.
        func shows(_ text: String, in name: String) -> Bool { InputCheck.readText(in: folder.appending(path: "\(name).png")).contains(text) }

        read(store, 30.4)
        picture("usage-alarms-none")
        let typing = InputCheck.typeUsageAlarms(in: PanelView().environment(store), levels: levels) { store.ringing.map(\.title) }
        set([40])
        picture("usage-alarms-one")
        set([35, 40, 60, 75, 100])
        picture("usage-alarms-five")
        read(store, 65)
        expect("several levels ring once", rings(store, "Side project: 5-hour limit at 65%"), "\(store.ringing.map(\.title))")
        expect("text", store.ringing.first?.body.hasSuffix(", in 2h 10m.") == true, store.ringing.first?.body ?? "nil")
        picture("usage-alarms-ringing")
        if let window = store.alarmWindow.contentView { save(window, folder.appending(path: "usage-alarm-window.png")) }
        expect("the percentage is in view", shows("at 65%", in: "usage-alarms-ringing") && shows("at 65%", in: "usage-alarm-window"))

        let field = InputCheck.pressReturnInField(PanelView().environment(store))
        expect("Return in a number field does not stop it", field && rings(store, "Side project: 5-hour limit at 65%"))

        let second = start()
        expect("rings again after a restart", rings(second, "Side project: 5-hour limit at 65%"))
        second.ringing.forEach(second.stop)
        read(second, 66)
        let third = start()
        read(third, 67)
        expect("an answered one does not", rings(second) && rings(third))
        read(store, 76)
        expect("the next level has the new text", rings(store, "Side project: 5-hour limit at 76%"), "\(store.ringing.map(\.title))")
        store.ringing.forEach(store.snooze)
        picture("usage-alarms-snoozed")
        read(store, 100)
        expect("it also replaces a snoozed one", rings(store, "Side project: 5-hour limit at 100%") && store.snoozed.isEmpty)
        read(store, 45, reset: reset + 18000)
        expect("a new period starts again", rings(store, "Side project: 5-hour limit at 45%"), "\(store.ringing.map(\.title))")
        set([35, 60])
        expect("removing the level stops it", rings(store))
        read(store, 70, age: 3600, reset: reset + 18000)
        expect("old numbers do not ring", rings(store))
        read(store, 70, 41, reset: reset + 18000)
        store.ringing.forEach(store.snooze)
        store.preferences.accounts[0].limits = .noLimits
        expect("no limits cancels a snoozed one", store.snoozed.isEmpty)
        store.preferences.accounts[0].limits = nil
        set([50], .weekly)
        read(store, 70, 52, reset: reset + 18000)
        let weekly = rings(store, "Side project: Weekly limit at 52%")
        // From the status line, by way of its file.
        store.ringing.forEach(store.stop)
        set([80])
        let file = store.bridge(for: store.preferences.accounts[0])!.usageURL
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let now = Int(Date().timeIntervalSince1970), end = Int((reset + 18000).timeIntervalSince1970)
        try? Data(#"{"captured_at":\#(now),"rate_limits":{"five_hour":{"used_percentage":81,"resets_at":\#(end)}}}"#.utf8).write(to: file)
        store.refresh()
        expect("the status line rings too", rings(store, "Side project: 5-hour limit at 81%"))
        store.removeAccount(store.preferences.accounts[0])
        expect("removing the account stops it", weekly && rings(store))

        // Another login in the same folder, and then "Clear saved usage": one alarm rings, one is snoozed, and the levels stay.
        func fresh() -> AppStore {
            defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences")
            for key in ["usageByAccount", "usageProgress"] { defaults.removeObject(forKey: key) }
            return start()
        }
        let cleared = fresh()
        cleared.preferences.accounts[0][levels: .fiveHour] = UsageLevels([40, 60])
        cleared.preferences.accounts[0][levels: .weekly] = UsageLevels([50])
        read(cleared, 30)
        read(cleared, 45, 41)
        cleared.ringing.forEach(cleared.snooze)
        read(cleared, 46, 55)
        let before = cleared.ringing.count == 1 && cleared.snoozed.count == 1
        cleared.clearUsage(cleared.preferences.accounts[0])
        cleared.refresh()
        expect("clearing the usage stops the alarms of the old login", before && rings(cleared) && cleared.snoozed.isEmpty)
        // The new login has another reset, and has used less of both limits.
        read(cleared, 20, 51, reset: reset - 3600)
        expect("its first numbers ring nothing", rings(cleared), "\(cleared.ringing.map(\.title))")
        read(cleared, 41, 52, reset: reset - 3600)
        expect("the levels stay and ring for the new login", rings(cleared, "Side project: 5-hour limit at 41%"), "\(cleared.ringing.map(\.title))")
        cleared.ringing.forEach(cleared.stop)

        // The usual name, and a very long one with the widest button. The name gives way, and never the percentage.
        for (file, name, minutes) in [("default", "", 10), ("long", String(repeating: "A very long account name ", count: 4), 299)] {
            let store = fresh()
            store.preferences.accounts[0].name = name
            store.preferences.accounts[0][levels: .fiveHour] = UsageLevels([90])
            store.preferences.snoozeMinutes = minutes
            read(store, 80)
            read(store, 100)
            let panel = "usage-alarms-name-\(file)", window = "usage-alarm-window-\(file)"
            capture(PanelView().environment(store), folder.appending(path: "\(panel).png"))
            if let content = store.alarmWindow.contentView { save(content, folder.appending(path: "\(window).png")) }
            store.preferences.snoozeMinutes = 10
            store.ringing.forEach(store.snooze)
            capture(PanelView().environment(store), folder.appending(path: "\(panel)-snoozed.png"))
            for (place, picture) in [("panel", panel), ("window", window), ("snoozed row", "\(panel)-snoozed")] {
                expect("\(file) name, percentage in the \(place)", shows("at 100%", in: picture))
            }
        }
        store.selectedAccount = nil
        let settings = fresh()
        capture(AccountsView().environment(settings).frame(width: 660, height: 500), folder.appending(path: "usage-settings.png"))
        expect("Settings tells about 5 minutes", shows("every 5 while", in: "usage-settings"))

        // With notifications, there is one for each new level, and the window stays closed.
        _ = fresh()
        for repeats in [false, true] {
            let store = start()
            store.notifications.actAsAuthorized()
            store.preferences.ringUntilStopped = repeats
            store.preferences.accounts[0][levels: .fiveHour] = UsageLevels(repeats ? [70, 80] : [40, 60])
            for used in repeats ? [66.0, 71, 72, 80] : [30.0, 41, 42, 60] { read(store, used) }
            let isRight = store.notifications.delivered.map(\.title) == (repeats ? [71, 80] : [41, 60]).map { "Side project: 5-hour limit at \($0)%" }
                && Set(store.notifications.delivered.map(\.id)).count == 1 && store.ringing.count == (repeats ? 1 : 0) && store.alarmWindow.contentView == nil
            // Snooze on the notification, and the next level after it.
            store.snooze(store.notifications.delivered.last!)
            let snoozes = store.ringing.isEmpty && store.snoozed.map(\.title) == ["Side project: 5-hour limit at \(repeats ? 80 : 60)%"]
            store.preferences.accounts[0][levels: .fiveHour] = UsageLevels(repeats ? [80, 90] : [60, 65])
            read(store, repeats ? 90 : 65)
            expect("notifications\(repeats ? " with a repeated sound" : "")", isRight && snoozes && store.snoozed.isEmpty && store.notifications.delivered.count == 3)
            store.ringing.forEach(store.stop)
        }
        defaults.removePersistentDomain(forName: name)
        return "usage alarms: " + steps.joined(separator: ", ") + "\n" + typing
    }
}

extension InputCheck {
    /// The words in a picture, read from its pixels, in one line.
    static func readText(in picture: URL) -> String {
        let request = VNRecognizeTextRequest()
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(url: picture).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    /// Puts the cursor into the first number field of the panel, and presses Return.
    static func pressReturnInField(_ panel: some View) -> Bool {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.7)
        guard let field = all(NSTextField.self, in: host).first(where: \.isEditable) else { return false }
        window.makeFirstResponder(field); wait()
        let isInField = field.currentEditor() != nil
        press("\r", 36, in: window); wait()
        return isInField && field.currentEditor() == nil
    }

    /// Adds, types, steps and removes usage alarms in the panel. The usage is 30%.
    static func typeUsageAlarms(in panel: some View, levels: () -> [Int], ringing: () -> [String]) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        /// In the order of reading.
        func views<T: NSView>(_ type: T.Type) -> [T] {
            all(type, in: host).filter { ($0 as? NSTextField)?.isEditable ?? true }.sorted { a, b in
                let (a, b) = (a.convert(a.bounds, to: nil), b.convert(b.bounds, to: nil))
                return abs(a.midY - b.midY) > 4 ? a.midY > b.midY : a.minX < b.minX
            }
        }
        func update() { wait(); window.setContentSize(host.fittingSize); wait() }
        func key(_ characters: String, _ code: UInt16) { press(characters, code, in: window); wait() }
        func type(_ text: String) { for c in text { key(String(c), 0) } }
        func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
        func click(_ view: NSView, up: Bool? = nil) {
            let box = frame(view)
            Self.click(NSPoint(x: box.midX, y: up.map { $0 ? box.maxY - box.height / 4 : box.minY + box.height / 4 } ?? box.midY), in: window)
            update()
        }
        /// The link buttons of the card: Add for each limit, and no Adjust, because there are real numbers.
        func add() { click(views(NSView.self).filter { "\(Swift.type(of: $0))" == "SwiftUIAppKitButton" }[0]) }
        func fields() -> [String] { views(NSTextField.self).map(\.stringValue) }
        /// A click selects the number, so that typing replaces it. The app does this only in the real key window, which is not this one.
        func enter(_ i: Int) {
            click(views(NSTextField.self)[i])
            (window.firstResponder as? NSText)?.selectAll(nil)
        }
        func remove(_ i: Int) {
            let box = frame(views(NSStepper.self)[i])
            Self.click(NSPoint(x: box.maxX + 24, y: box.midY), in: window)
            update()
        }
        var steps: [String] = []
        func expect(_ name: String, _ expected: [Int], shown: [String]? = nil) {
            let shown = shown ?? expected.map(String.init)
            let isRight = levels() == expected && fields() == shown && ringing().isEmpty
            steps.append("\(name) \(isRight ? "ok" : "WRONG (\(levels()), shown \(fields()), ringing \(ringing()))")")
        }
        RunLoop.main.run(until: .now + 0.6); update()
        expect("none at the start", [])
        add(); expect("Add", [50])
        type("4"); expect("a half number does not count", [50], shown: ["4"])
        type("0"); key("\r", 36); expect("type 40 over it", [40])
        add(); type("60"); add(); expect("Add takes the typed number over", [40, 50, 60])
        type("35\r"); expect("sorted", [35, 40, 60])
        // The order changes when the cursor leaves the first field. It must still go to the field that was clicked.
        enter(0); type("50"); enter(1); type("45\r")
        expect("the cursor goes to the clicked level", [45, 50, 60])
        enter(0); type("60\r"); expect("no doubles", [45, 50, 60])
        enter(0); key("\u{7F}", 51); key("\r", 36); expect("an empty field gives the old number", [45, 50, 60])
        enter(2); type("150"); key("\u{3}", 76); expect("at most 100", [45, 50, 100])
        for _ in 0..<2 { click(views(NSStepper.self)[1], up: true) }; expect("buttons up", [45, 52, 100])
        click(views(NSStepper.self)[2], up: true); expect("stays at 100", [45, 52, 100])
        click(views(NSStepper.self)[1], up: false); expect("button down", [45, 51, 100])
        enter(0); for _ in 0..<7 { key("\u{F700}", 126) }; expect("arrow keys up, not past the next one", [50, 51, 100])
        for _ in 0..<3 { key("\u{F701}", 125) }; expect("arrow keys down", [47, 51, 100])
        enter(0); type("30"); key("\u{F700}", 126); expect("arrow up right after typing", [31, 51, 100])
        enter(1); type("61"); key("\u{F701}", 125); expect("arrow down right after typing", [31, 60, 100])
        enter(1); type("47"); click(views(NSStepper.self)[1], up: true); expect("button right after typing", [31, 48, 100])
        // The order changes at the same time.
        enter(0); type("70"); key("\u{F700}", 126); expect("arrow up, to another place", [48, 71, 100])
        key("\u{F700}", 126); expect("the cursor goes with it", [48, 72, 100])
        enter(0); type("20"); remove(1); expect("Remove, while another number is typed", [20, 100])
        key("\u{7F}", 51); expect("the cursor is still there", [20, 100], shown: ["2", "100"])
        window.resignKey(); wait(); expect("closing the panel finishes the number", [2, 100])
        remove(0); remove(0); expect("Remove all", [])
        return "typing usage alarms: " + steps.joined(separator: ", ")
    }
}
#endif
