#if DEBUG
import SwiftUI

/// Types and clicks in a real DurationField, with events sent only to its own window off screen.
/// Nothing reaches other apps, and the window does not take the keyboard from the user.
enum InputCheck {
    @Observable final class Model { var minutes = 0 }

    final class Window: NSWindow {
        // The fields behave as in the focused panel, without taking the real focus.
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    private struct Host: View {
        @Bindable var model: Model
        var body: some View {
            DurationField(kind: .fiveHour, minutes: $model.minutes).padding()
                // Like the editor, which fills in the time left as it opens.
                .onAppear { model.minutes = 134 }
        }
    }

    static func run() -> String {
        let model = Model()
        let (host, window) = open(Host(model: model))
        wait()

        func byPosition(_ views: [NSView]) -> [NSView] {
            views.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        }
        let fields = byPosition(all(NSTextField.self, in: host).filter(\.isEditable))
        let steppers = byPosition(all(NSStepper.self, in: host))
        guard fields.count == 2, steppers.count == 2 else { return "input: found \(fields.count) fields, \(steppers.count) steppers" }

        func key(_ characters: String, _ code: UInt16) { press(characters, code, in: window); wait() }
        func click(_ view: NSView, up: Bool) {
            let box = view.convert(view.bounds, to: nil)
            let point = NSPoint(x: box.midX, y: up ? box.maxY - box.height / 4 : box.minY + box.height / 4)
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            window.sendEvent(event(.leftMouseDown))
            RunLoop.main.run(until: .now + 0.05)
            window.sendEvent(event(.leftMouseUp))
            wait()
        }

        var steps: [String] = []
        func expect(_ name: String, _ minutes: Int) {
            steps.append("\(name) \(model.minutes == minutes ? "ok" : "WRONG (\(model.minutes), expected \(minutes))")")
        }
        func shown() -> String { fields.map { ($0 as! NSTextField).stringValue }.joined(separator: ":") }
        expect("opens with 2:14", 134)
        steps.append("shows \(shown())")
        window.makeFirstResponder(fields[0]); wait()
        key("3", 20); expect("type 3 h", 194)
        key("\u{7F}", 51); expect("delete", 14)
        key("9", 25); expect("type 9 h, limited to 5", 300)
        model.minutes = 0; wait()
        key("\u{7F}", 51)
        key("2", 19); expect("type 2 h", 120)
        window.makeFirstResponder(fields[1]); wait()
        key("4", 21); key("5", 23); expect("type 45 min", 165)
        key("\u{F700}", 126); expect("arrow up", 166)
        key("\u{F701}", 125); expect("arrow down", 165)
        click(steppers[0], up: true); expect("button up", 225)
        click(steppers[1], up: false); expect("button down", 224)
        click(steppers[0], up: false); expect("hours down", 164)
        click(steppers[1], up: true); expect("minutes up", 165)
        RunLoop.main.run(until: .now + 0.8); expect("no repeat after release", 165)
        steps.append("shows \(shown())")
        window.orderOut(nil)
        return "input: " + steps.joined(separator: ", ")
    }

    /// The length must stay between 1 minute and 5 hours, also while the field is empty for a moment.
    static func typeSnoozeLength(in settings: some View, saved: () -> Int) -> String {
        let (host, window) = open(settings)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.4)
        guard let field = all(NSTextField.self, in: host).first(where: { $0.isEditable }) else { return "snooze length: WRONG, no field" }
        window.makeFirstResponder(field); wait()
        var steps: [String] = []
        func expect(_ name: String, _ minutes: Int) { steps.append("\(name) \(saved() == minutes ? "ok" : "WRONG (\(saved()))")") }
        func key(_ characters: String, _ code: UInt16) { press(characters, code, in: window); wait() }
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

    /// The buttons in window coordinates, from the top and from the left. SwiftUI uses one kind of view for normal buttons, and one for links.
    /// The first kind is right only in a window that has just opened, because SwiftUI does not move these views later.
    static func buttons(in content: NSView) -> [NSRect] {
        all(NSView.self, in: content).filter { ["KeyViewProxy", "SwiftUIAppKitButton"].contains("\(type(of: $0))") }.map { $0.convert($0.bounds, to: nil) }
            .sorted { ($0.maxY, $1.minX) > ($1.maxY, $0.minX) }
    }

    /// Clicks a button of the alarm window like a mouse: Stop, or the lower one, Snooze. For an alarm with a short text.
    static func clickRight(in content: NSView, lower: Bool) {
        click(fromTopRight: CGSize(width: 50, height: lower ? 56 : 26), in: content)
    }

    static func click(fromTopRight distance: CGSize, in content: NSView) {
        if let window = content.window { click(NSPoint(x: content.bounds.maxX - distance.width, y: content.bounds.maxY - distance.height), in: window) }
    }

    /// Another alarm starts to ring behind the first one. A click on the first one must count at once.
    /// The rows that are new, or that have moved under the pointer, must wait.
    static func answerWhileAnotherRings(_ panel: some View, ring: () -> Void, alarms: () -> (ringing: [String], snoozed: [String])) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        func update() { RunLoop.main.run(until: .now + 0.05); window.setContentSize(host.fittingSize); host.layoutSubtreeIfNeeded() }
        func pause() { update(); RunLoop.main.run(until: .now + 0.7) }
        /// From the top of the panel, which stays in its place.
        func fromTop() -> [NSRect] { buttons(in: host).map { $0.offsetBy(dx: 0, dy: -host.bounds.height) } }
        func click(_ button: NSRect) { self.click(NSPoint(x: button.midX, y: button.midY + host.bounds.height), in: window) }
        pause()
        let first = fromTop()
        guard alarms() == (["First"], ["Snoozed"]), first.count > 3 else { return "a new alarm behind: WRONG, \(alarms()), \(first.count) buttons" }
        let (stop, cancel) = (first[1], first[2])
        var steps: [String] = []
        func expect(_ name: String, _ ringing: [String], _ snoozed: [String]) {
            steps.append("\(name) \(alarms() == (ringing, snoozed) ? "ok" : "WRONG (ringing \(alarms().ringing), snoozed \(alarms().snoozed))")")
        }
        ring(); update()
        guard let movedCancel = fromTop().first(where: { $0.size == cancel.size }), movedCancel.minY < cancel.minY else { return "a new alarm behind: WRONG, no new row" }
        let newStop = stop.offsetBy(dx: 0, dy: movedCancel.minY - cancel.minY)
        click(newStop); expect("Stop of the new row waits", ["First", "Second"], ["Snoozed"])
        click(movedCancel); expect("Cancel of the moved row waits", ["First", "Second"], ["Snoozed"])
        click(stop); expect("Stop of the first row counts", ["Second"], ["Snoozed"])
        pause(); ring(); update()
        press("\r", 36, in: window); expect("Return counts", ["Third"], ["Snoozed"])
        // The same places work after the pause.
        pause(); ring(); pause()
        click(movedCancel); expect("later Cancel works", ["Third", "Fourth"], [])
        pause()
        click(newStop); expect("Stop of the new row too", ["Third"], [])
        return "a new alarm behind, in the panel: " + steps.joined(separator: ", ")
    }

    /// Types in the description while it is at the lower edge of the part that scrolls. The whole field must stay in view, and the cursor
    /// with it. The panel must not move without a need.
    static func typeAtLowerEdge(in panel: some View) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        guard let field = descriptionField(host, window), let area = field.enclosingScrollView, let content = area.documentView else { return "lower edge: WRONG, no field" }
        var steps: [String] = []
        func expect(_ name: String, _ isRight: Bool, _ detail: String = "") { steps.append("\(name) " + (isRight ? "ok" : "WRONG" + detail)) }
        func offset() -> CGFloat { area.contentView.bounds.minY }
        /// Puts the lower edge of the area at this distance below the top of the field.
        func scroll(_ distance: CGFloat) {
            area.contentView.scroll(to: NSPoint(x: 0, y: field.convert(field.bounds, to: content).minY + distance - area.contentView.bounds.height))
            area.reflectScrolledClipView(area.contentView)
            wait()
        }
        func isFieldInView() -> Bool { area.contentView.bounds.contains(field.convert(field.bounds, to: content)) }
        /// Counts the keys after which a part of the field is out of view.
        func type(_ text: String) -> Int {
            text.reduce(0) { hidden, c in
                press(c == "\n" ? "\r" : String(c), c == "\n" ? 36 : 0, in: window)
                // A busy Mac can need a moment longer.
                let end = Date(timeIntervalSinceNow: 0.5)
                repeat { RunLoop.main.run(until: .now + 0.05) } while !isFieldInView() && Date() < end
                return hidden + (isFieldInView() ? 0 : 1)
            }
        }
        expect("the open form does not scroll", offset() == 0 && !isFieldInView(), " (\(offset()))")
        window.makeFirstResponder(field)
        scroll(field.bounds.height)
        let start = offset()
        expect("starts at the edge", isFieldInView() && start > 0, " (\(start))")
        var hidden = type("Send it")
        expect("one line does not scroll", hidden == 0 && offset() == start, " (cut off after \(hidden) keys, \(start), \(offset()))")
        hidden = type(" to the team and ask everyone for the open points before lunch")
        expect("long text", hidden == 0, " (cut off after \(hidden) keys)")
        hidden = type("\n\n")
        expect("Return", hidden == 0, " (cut off after \(hidden) keys)")
        // Only the upper half of the field is in view, and the cursor is below.
        scroll(field.bounds.height / 2)
        hidden = type("x")
        expect("a hidden cursor comes back", hidden == 0, " (cut off)")
        guard let editor = window.firstResponder as? NSTextView else { return "lower edge: WRONG, no cursor" }
        editor.selectAll(nil)
        _ = type("x")
        // With enough space below, the field can grow without a move.
        scroll(field.bounds.height + 70)
        let free = offset()
        hidden = type("\n\nabc")
        expect("no jump in the middle", hidden == 0 && offset() == free, " (cut off after \(hidden) keys, \(free), \(offset()))")
        return "typing at the lower edge: " + steps.joined(separator: ", ")
    }

    /// The height of the part of the panel that scrolls.
    static func scrollHeight(in host: NSView) -> CGFloat { all(NSScrollView.self, in: host).first?.bounds.height ?? 0 }

    /// Double-clicks and holds Return on the first of several ringing alarms. Each gesture must answer one alarm, and the next one must work again.
    static func answerInPanel(_ panel: some View, alarms: () -> (ringing: [String], snoozed: [String])) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        func pause() { RunLoop.main.run(until: .now + 0.7) }
        pause()
        window.setContentSize(host.fittingSize)
        pause()
        var (ringing, snoozed) = alarms()
        var steps = ["\(ringing.count) alarms"]
        func expect(_ name: String, snoozes: Bool = false) {
            if snoozes { snoozed.append(ringing[0]) }
            ringing.removeFirst()
            let isRight = alarms() == (ringing, snoozed)
            steps.append("\(name) \(isRight ? "ok" : "WRONG (ringing \(alarms().ringing), snoozed \(alarms().snoozed))")")
            (ringing, snoozed) = alarms()
            pause()
        }
        func doubleClick(right: CGFloat) { for _ in 0..<2 { click(NSPoint(x: host.bounds.maxX - right, y: host.bounds.maxY - 36), in: window) } }
        guard ringing.count == 6 else { return "answers in the panel: WRONG, \(ringing.count) alarms" }
        doubleClick(right: 46); expect("double-click on Stop")
        guard ringing.count > 1 else { return "answers in the panel: " + steps.joined(separator: ", ") }
        doubleClick(right: 110); expect("double-click on Snooze", snoozes: true)
        guard ringing.count > 1 else { return "answers in the panel: " + steps.joined(separator: ", ") }
        press("\r", 36, repeats: 8, in: window); expect("held Return")
        guard ringing.count > 1 else { return "answers in the panel: " + steps.joined(separator: ", ") }
        press("\r", 36, in: window); expect("Return once more")
        return "answers in the panel: " + steps.joined(separator: ", ")
    }

    static func click(_ point: NSPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            window.sendEvent(event)
            RunLoop.main.run(until: .now + 0.05)
        }
    }

    /// After undo and redo, the text on screen and the saved text must be the same, in the name and in the description.
    static func undo(in panel: some View, saved: @escaping () -> CustomAlarm) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        guard let field = descriptionField(host, window),
              let name = all(NSTextField.self, in: host).first(where: { $0.isEditable && $0.frame.width > 150 && $0 !== field }) else { return "undo: WRONG, no fields" }
        var steps: [String] = []
        for (title, field, text) in [("name", name, { saved().label }), ("description", field, { saved().note ?? "" })] as [(String, NSTextField, () -> String)] {
            window.makeFirstResponder(field); wait()
            guard let editor = window.firstResponder as? NSTextView, let undo = editor.undoManager else { return "undo: WRONG, no undo in \(title)" }
            let start = editor.string
            editor.setSelectedRange(NSRange(location: (start as NSString).length, length: 0))
            for c in "One" { press(String(c), 0, in: window) }
            editor.breakUndoCoalescing()
            if title == "description" { press("\r", 36, in: window); editor.breakUndoCoalescing() }
            for c in "two" { press(String(c), 0, in: window) }
            wait()
            let typed = editor.string
            func expect(_ step: String, _ isExpected: Bool) {
                wait()
                steps.append("\(title) \(step) \(isExpected && text() == editor.string ? "ok" : "WRONG (shown \(editor.string.debugDescription), saved \(text().debugDescription))")")
            }
            expect("typed", typed.hasSuffix("two"))
            undo.undo(); expect("undo", editor.string != typed)
            var count = 1
            while undo.canUndo, editor.string != start, count < 10 { undo.undo(); count += 1; wait() }
            expect("undo all", editor.string == start)
            for _ in 0..<count { undo.redo() }
            expect("redo all", editor.string == typed)
        }
        return "undo: " + steps.joined(separator: ", ")
    }

    /// Types a description in the panel, with the form of the alarm open. The panel may grow with a new line, but not with the first letter.
    static func typeDescription(in panel: some View, saved: () -> String?) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        guard let field = descriptionField(host, window) else { return "description: WRONG, no field" }
        func height() -> Int { wait(); return Int(host.fittingSize.height) }
        func type(_ text: String) { for c in text { press(String(c), 0, in: window); RunLoop.main.run(until: .now + 0.005) } }

        var heights = [height()]
        window.makeFirstResponder(field); wait()
        type("S"); heights.append(height())
        type("end it to the team"); heights.append(height())
        let first = saved()
        for _ in 0..<5 { type(" and one more line of text for this alarm"); heights.append(height()) }
        let inside = field.convert(field.bounds, to: nil).width <= host.bounds.width
        let long = saved()?.count ?? 0
        return "description: saved \(first ?? "nil"), \(long) characters, heights \(heights), first letter keeps the height \(heights[0] == heights[1]), inside \(inside)"
    }

    /// Return must add a line at the cursor and select nothing. The field grows to four lines and then scrolls.
    static func pressReturn(in panel: some View, saved: () -> String?) -> String {
        let (host, window) = open(panel)
        defer { window.orderOut(nil) }
        guard let field = descriptionField(host, window) else { return "return: WRONG, no field" }
        window.makeFirstResponder(field); wait()
        guard let editor = window.firstResponder as? NSTextView else { return "return: WRONG, the field cannot be edited" }
        func type(_ text: String) { for c in text { press(String(c), 0, in: window) }; wait() }
        func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) { press(characters, code, modifiers, in: window); wait() }

        var steps: [String] = []
        func expect(_ name: String, _ text: String, cursor: Int) {
            let isRight = saved() == text && editor.string == text && editor.selectedRange() == NSRange(location: cursor, length: 0)
            steps.append("\(name) \(isRight ? "ok" : "WRONG (\((saved() ?? "nil").debugDescription), selected \(editor.selectedRange()))")")
        }
        var heights: [Int] = []
        func measure() { heights.append(Int(host.fittingSize.height)) }
        type("Buy milk"); measure()
        key("\r", 36); expect("at the end", "Buy milk\n", cursor: 9)
        type("x"); expect("next letter", "Buy milk\nx", cursor: 10); measure()
        for _ in 0..<7 { key("\u{F702}", 123, [.function, .numericPad]) }
        key("\r", 36); expect("in the middle", "Buy\n milk\nx", cursor: 4)
        type("y"); expect("next letter", "Buy\ny milk\nx", cursor: 5); measure()
        key("\u{3}", 76, .numericPad); type("k"); expect("keypad Enter", "Buy\ny\nk milk\nx", cursor: 7); measure()
        key("\r", 36, .shift); type("s"); expect("Shift-Return", "Buy\ny\nk\ns milk\nx", cursor: 9); measure()
        editor.setSelectedRange(NSRange(location: 4, length: 3))
        key("\r", 36); expect("replaces only a selection", "Buy\n\n\ns milk\nx", cursor: 5)
        editor.moveToEndOfDocument(nil)
        for _ in 0..<3 { key("\r", 36) }
        type("end"); expect("more lines", "Buy\n\n\ns milk\nx\n\n\nend", cursor: 20); measure()
        let line = window.convertFromScreen(editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil))
        let frame = field.convert(field.bounds, to: nil)
        steps.append("cursor in view \(frame.minY <= line.minY && line.maxY <= frame.maxY ? "ok" : "WRONG (\(line), field \(frame))")")
        // Heights with 1, 2, 3, 4, 5 and 8 lines. The field gets a few points higher when it starts to scroll, but not a line.
        let growth = zip(heights, heights.dropFirst()).map { $1 - $0 }
        steps.append("grows to four lines \(growth.prefix(3).allSatisfy { $0 > 10 } && growth[3] < 10 && growth[4] == 0 ? "ok" : "WRONG") \(heights)")
        return "return: " + steps.joined(separator: ", ")
    }

    /// A long text must scroll inside a small window. Off screen, macOS ignores the wheel, so this only compares the sizes.
    static func measureLongText(in alarm: some View) -> String {
        let (host, window) = open(alarm)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: .now + 0.4)
        guard let area = all(NSScrollView.self, in: host).first, let text = area.documentView else { return "long alarm: WRONG, no scroll area" }
        return "long alarm: window \(Int(host.fittingSize.height)) high, text \(Int(text.frame.height)), shown \(Int(area.contentView.bounds.height))"
    }

    static func open(_ view: some View) -> (NSView, Window) {
        let host = NSHostingView(rootView: view)
        let window = Window(contentRect: NSRect(origin: .init(x: -5000, y: -5000), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        return (host, window)
    }

    /// The lower one of the two wide fields in the form of an own alarm.
    private static func descriptionField(_ host: NSView, _ window: Window) -> NSTextField? {
        RunLoop.main.run(until: .now + 0.6)
        window.setContentSize(host.fittingSize)
        wait()
        let fields = all(NSTextField.self, in: host).filter { $0.isEditable && $0.frame.width > 150 }
        return fields.count == 2 ? fields.min { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY } : nil
    }

    static func wait() { RunLoop.main.run(until: .now + 0.15) }

    static func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }

    /// With `repeats`, the key is held down for a while.
    static func press(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], repeats: Int = 0, in window: NSWindow) {
        for (i, type) in ([.keyDown] + Array(repeating: .keyDown, count: repeats) + [.keyUp] as [NSEvent.EventType]).enumerated() {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: type == .keyDown && i > 0, keyCode: code) {
                // Through the queue of this app, so that it is the current event, like a real key.
                NSApp.postEvent(event, atStart: true)
                if let event = NSApp.nextEvent(matching: [.keyDown, .keyUp], until: .now, inMode: .default, dequeue: true) { window.sendEvent(event) }
                if repeats > 0 { RunLoop.main.run(until: .now + 0.12) }
            }
        }
    }
}
#endif
