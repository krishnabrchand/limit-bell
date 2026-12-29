#if DEBUG
import AppKit

/// Draws cards with and without "Adjust", and checks in a whole app which reset time counts: the reported one, or the one set by hand.
/// Like the other pictures, with sample data and with its own preferences and folders.
extension Snapshots {
    static func adjust(to folder: URL) -> String {
        let name = root.appending(path: "adjust").path
        let defaults = UserDefaults(suiteName: name)!
        var steps: [String] = []
        func expect(_ name: String, _ isRight: Bool, _ detail: String = "") { steps.append("\(name) " + (isRight ? "ok" : "WRONG \(detail)")) }
        func start(_ preferences: Preferences, usage: [UUID: UsageSnapshot] = [:]) -> AppStore {
            for key in ["usageProgress", "ringingAlarms", "snoozedAlarms", "missedAlarms"] { defaults.removeObject(forKey: key) }
            defaults.set(try? JSONEncoder().encode(preferences), forKey: "preferences")
            defaults.set(try? JSONEncoder().encode(usage), forKey: "usageByAccount")
            let store = AppStore(defaults: defaults, dataDirectory: root.appending(path: "adjust-data"))
            store.notifications.isSchedulingEnabled = false
            store.areToolsEnabled = false
            store.refresh()
            return store
        }
        /// The user sees the card, so this reads the words in the finished picture.
        func expect(_ step: String, _ store: AppStore, _ picture: String, adjust: Int, _ words: String..., not hidden: String = "Set the reset") {
            let file = folder.appending(path: "\(picture).png")
            capture(PanelView(store), file)
            let text = InputCheck.readText(in: file)
            // The button can stand between the two lines of a longer text.
            let rest = text.replacingOccurrences(of: "Adjust ", with: "")
            expect(step, text.components(separatedBy: "Adjust").count - 1 == adjust && words.allSatisfy(rest.contains) && !rest.contains(hidden), "(\(text))")
        }

        // Both times are set by hand, as an older version saved them. The hand-set 5-hour time has passed.
        var preferences = Preferences()
        preferences.ringUntilStopped = true
        preferences.accounts[0].folder = root.appending(path: "adjust-login").path
        preferences.accounts[0].fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 0)
        preferences.accounts[0].manual = ManualTimes(fiveHourEnabled: true, fiveHourReset: Date(timeIntervalSinceNow: -7200), weeklyEnabled: true)
        let id = preferences.accounts[0].id
        func numbers(_ used: Double = 24, reset: Date? = Date(timeIntervalSinceNow: 7830), weekly: Double? = 41, age: TimeInterval = 0) -> UsageSnapshot {
            UsageSnapshot(capturedAt: Date(timeIntervalSinceNow: -age), fiveHour: UsageWindow(usedPercentage: used, resetsAt: reset),
                          weekly: weekly.map { UsageWindow(usedPercentage: $0, resetsAt: Date(timeIntervalSinceNow: 280000)) }, plan: "max")
        }
        let saved = start(preferences, usage: [id: numbers()])
        expect("real numbers", saved, "adjust-real-numbers", adjust: 0, "24%", "in 2h 10m", not: "set by you")
        expect("the values set by hand are still saved", saved.preferences.accounts[0].manual == preferences.accounts[0].manual)
        // A long path without spaces must not leave the card.
        saved.setSampleProblem(ToolTurns.text(.silent(seconds: 30), URL(filePath: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"), version: "0.177.4",
                                              ToolTurns.Provider(name: "Codex", missing: "", instead: "", account: "") { $0 }), id)
        expect("a failed reading", saved, "adjust-failed-reading", adjust: 0, "did not answer", "in 2h 10m", not: "If this stays")
        saved.setSampleUsage(numbers(0, reset: nil), id)
        expect("no period runs", saved, "adjust-no-period", adjust: 0, "Starts with your next message", not: "set by you")
        saved.setSampleUsage(numbers(80, reset: Date(timeIntervalSinceNow: -60)), id)
        expect("the reset has passed", saved, "adjust-reset-passed", adjust: 0, not: "set by you")
        // One report lacks the 5-hour limit. It goes, as for every plan without it, and the old time set by hand does not come back.
        var weekly = numbers()
        weekly.fiveHour = nil
        saved.setSampleUsage(weekly, id)
        expect("a report without the 5-hour limit", saved, "adjust-missing-limit", adjust: 0, "41%", not: "5-hour limit")
        let old = start(preferences, usage: [id: numbers(reset: Date(timeIntervalSinceNow: -90000), age: 100000)])
        old.setSampleProblem("Claude Code was not found on this Mac. Install it and sign in, or set the times yourself.", id)
        expect("no numbers for more than a day", old, "adjust-long-failure", adjust: 0, "was not found", "If this stays", not: "set by you")
        saved.preferences.accounts[0].isAutomatic = false
        expect("automatic reading is off", saved, "adjust-automatic-off", adjust: 2, "set by you")
        saved.preferences.accounts[0].isAutomatic = true
        saved.clearUsage(saved.preferences.accounts[0])
        saved.refresh()
        expect("cleared, so no numbers", saved, "adjust-no-numbers", adjust: 2, "set by you")

        // The box is open at the moment when the first numbers arrive.
        let box = folder.appending(path: "adjust-box.png")
        let (isOpen, closes) = InputCheck.adjust(PanelView(saved), box) { saved.setSampleUsage(numbers(), id) }
        expect("the box is there without numbers", isOpen)
        expect("it goes when numbers arrive", closes)

        // This plan has only a weekly limit. A 5-hour time that the user has set stays as it is.
        expect("only the week is reported", start(preferences, usage: [id: weekly]), "adjust-weekly-plan", adjust: 1, "5-hour limit", "41%")

        // Rings at the reported reset, not at the time set by hand, and once. The numbers arrive before both.
        preferences.accounts[0].manual.fiveHourReset = Date(timeIntervalSinceNow: 2)
        let reset = Date(timeIntervalSinceNow: 4)
        let ringing = start(preferences)
        ringing.setSampleUsage(numbers(reset: reset), id)
        ringing.refresh()
        func titles(_ date: Date) -> [String] {
            RunLoop.main.run(until: date + 0.3)
            ringing.refresh()
            return ringing.ringing.map(\.title)
        }
        expect("no alarm at the time set by hand", titles(preferences.accounts[0].manual.fiveHourReset) == [])
        expect("the alarm at the reported reset", titles(reset) == ["Claude: 5-hour limit reset"])
        ringing.ringing.forEach(ringing.stop)
        expect("only once", titles(reset) == [])

        // Without real numbers, the user sets the times.
        var gemini = Account(provider: .gemini, isAutomatic: false)
        gemini.manual = ManualTimes(fiveHourEnabled: true, fiveHourReset: Date(timeIntervalSinceNow: 7830))
        gemini.fiveHourAlarm = ResetAlarm(isEnabled: true, minutesBefore: 10)
        preferences.accounts = [gemini]
        expect("Gemini", start(preferences), "panel-gemini", adjust: 2, "in 2h 10m (set by you)", "Reset time not set")
        defaults.removePersistentDomain(forName: name)
        return "adjust: " + steps.joined(separator: ", ")
    }
}

extension InputCheck {
    /// Opens the first box of "Adjust", and saves a picture. Tells if the box was there, and if it is gone after `numbersArrive`.
    static func adjust(_ panel: PanelView, _ picture: URL, numbersArrive: () -> Void) -> (isOpen: Bool, closes: Bool) {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        func text(_ file: URL) -> String {
            RunLoop.main.run(until: .now + 0.4)
            CheckTools.save(host, file)
            return readText(in: file)
        }
        _ = text(picture)
        let links = all(Press.self, in: host).filter { $0.look.title == "Adjust" }.map { $0.convert($0.bounds, to: nil) }
        guard let first = links.max(by: { $0.midY < $1.midY }) else { return (false, false) }
        click(NSPoint(x: first.midX, y: first.midY), in: window)
        let isOpen = text(picture).contains("Set the reset time myself")
        numbersArrive()
        let after = text(picture.deletingLastPathComponent().appending(path: "adjust-box-after.png"))
        return (isOpen, !after.contains("Set the reset time myself") && !after.contains("Adjust"))
    }
}
#endif
