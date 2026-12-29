import AppKit

/// Something to click. It also works with the space bar, if macOS lets the keyboard reach all controls, and with VoiceOver.
class Control: Part {
    var isEnabled = true
    private(set) var isPressed = false { didSet { if isPressed != oldValue { needsDisplay = true } } }
    var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6) }
    /// Only here a click counts.
    var target: NSRect { bounds }
    /// At once when the button goes down, as for a menu.
    var actsAtOnce: Bool { false }
    func press() {}

    override var mouseDownCanMoveWindow: Bool { false }
    // A click leaves the cursor in the field where the user types.
    override var acceptsFirstResponder: Bool { isEnabled && NSApp.isFullKeyboardAccessEnabled && NSApp.currentEvent?.type != .leftMouseDown }
    override var canBecomeKeyView: Bool { isEnabled && NSApp.isFullKeyboardAccessEnabled && super.canBecomeKeyView }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, target.contains(convert(event.locationInWindow, from: nil)) else { return }
        if actsAtOnce { act(press) } else { isPressed = true }
    }
    override func mouseDragged(with event: NSEvent) { if isEnabled, !actsAtOnce { isPressed = target.contains(convert(event.locationInWindow, from: nil)) } }
    override func mouseUp(with event: NSEvent) {
        guard isPressed else { return }
        isPressed = false
        if window != nil { act(press) }
    }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " ", isEnabled { act(press) } else { super.keyDown(with: event) }
    }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityPerformPress() -> Bool {
        if isEnabled { act(press) }
        return isEnabled
    }
}

// MARK: Buttons and menus

enum MenuEntry {
    case item(String, isOn: Bool = false, () -> Void)
    case line

    static func open(_ entries: [MenuEntry], below view: NSView, covering: Bool) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            switch entry {
            case .line: menu.addItem(.separator())
            case let .item(title, isOn, action):
                let item = NSMenuItem(title: title, action: #selector(Choice.choose), keyEquivalent: ""), choice = Choice(action)
                (item.target, item.representedObject, item.state) = (choice, choice, isOn ? .on : .off)
                menu.addItem(item)
            }
        }
        let current = covering ? menu.items.first { $0.state == .on } : nil
        menu.minimumWidth = covering ? view.bounds.width : 0
        menu.popUp(positioning: current, at: covering ? NSPoint(x: 0, y: 0) : NSPoint(x: 0, y: view.bounds.maxY + 4), in: view)
    }

    private final class Choice: NSObject {
        private let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func choose() { action() }
    }
}

final class Press: Control {
    /// `prominent` is for the usual answer: blue in the window that the user works in.
    enum Style { case bordered, prominent, link, plain }
    struct Look {
        var title: String?
        var symbol: String?
        var style = Style.bordered
        var face = Face.body
        var color: NSColor?
        var isSmall = false
        var width: CGFloat?
        var menu: [MenuEntry]?
    }
    var look = Look()
    var action: () -> Void = {}
    private var gap: CGFloat { look.menu == nil ? 7 : 2.5 }
    /// Before the symbol of a menu.
    private var lead: CGFloat { look.menu == nil ? 0 : 3 }

    private var hasBox: Bool { look.style == .bordered || look.style == .prominent }
    private var sign: Sign? { look.symbol.map { Sign(name: $0, face: look.menu == nil ? look.face : Face(size: 12.5), color: symbolColor) } }
    private var titleSize: NSSize {
        look.title.map { NSSize(width: look.face.width($0), height: look.face.line) } ?? .zero
    }
    private var symbolColor: NSColor { !isEnabled ? Ink.tertiary : look.menu != nil ? Ink.text : look.color ?? Ink.secondary }
    override var actsAtOnce: Bool { look.menu != nil }
    override var fills: Bool { hasBox && look.width == .infinity }

    override func size(in width: CGFloat) -> NSSize {
        let title = titleSize, symbol = sign?.size ?? .zero
        var size = NSSize(width: title.width + symbol.width + (look.title != nil && look.symbol != nil ? gap : 0), height: max(title.height, symbol.height))
        if hasBox { size = NSSize(width: size.width + (look.isSmall ? 20 : 24), height: look.isSmall ? 20 : 24) }
        if look.menu != nil { size.width += lead + 12 }
        if let width = look.width, width.isFinite { size = NSSize(width: width, height: width) }
        return size
    }

    override func draw(_ dirtyRect: NSRect) {
        let isBlue = look.style == .prominent && isActive && isEnabled
        if hasBox {
            (isBlue ? Ink.accent : isEnabled ? Ink.button : Ink.disabled).setFill()
            shape.fill()
            if isPressed { Ink.button.setFill(); shape.fill() }
        }
        let size = size(in: .infinity), title = titleSize
        var x = hasBox || look.width != nil ? (bounds.width - size.width) / 2 + (hasBox ? (look.isSmall ? 10 : 12) : 0) : lead
        if let sign {
            let width = look.width.map { $0.isFinite ? $0 : sign.size.width } ?? sign.size.width
            var sign = sign
            if isPressed { sign.color = Ink.text }
            sign.draw(in: NSRect(x: x, y: 0, width: width, height: bounds.height))
            x += width + gap
        }
        if let string = look.title {
            var color = look.color ?? (look.style == .link ? Ink.link : Ink.text)
            if isBlue { color = Ink.white }
            if !isEnabled { color = Ink.tertiary } else if isPressed, !hasBox { color = Ink.secondary }
            look.face.draw(string, color, x: x, in: bounds)
            x += title.width + 4
        }
        if look.menu != nil { Sign(name: "chevron.down", face: Face(size: 7.5, weight: .bold), color: Ink.text).draw(in: NSRect(x: x - 0.5, y: 0.5, width: 8, height: bounds.height)) }
    }

    override func press() { if let menu = look.menu { MenuEntry.open(menu, below: self, covering: false) } else { action() } }
    override func accessibilityRole() -> NSAccessibility.Role? { look.menu != nil ? .menuButton : look.style == .link ? .link : .button }
    override func accessibilityLabel() -> String? { super.accessibilityLabel().flatMap { $0.isEmpty ? nil : $0 } ?? look.title }
    override func isAccessibilityElement() -> Bool { true }
}

func button(_ title: String, _ style: Press.Style = .bordered, face: Face? = nil, small: Bool = false, enabled: Bool = true, wide: Bool = false, _ action: @escaping () -> Void) -> Element {
    Element(Press.self) {
        $0.look = Press.Look(title: title, style: style, face: face ?? (small ? .small : style == .link ? .callout : .body), isSmall: small, width: wide ? .infinity : nil)
        ($0.isEnabled, $0.action) = (enabled, action)
    }
}

/// `width`: the size of the square around a symbol that stands alone.
func button(symbol: String, title: String? = nil, face: Face = .body, color: NSColor? = nil, width: CGFloat? = nil, _ action: @escaping () -> Void) -> Element {
    Element(Press.self) { ($0.look, $0.action) = (Press.Look(title: title, symbol: symbol, style: .plain, face: face, color: color ?? Ink.secondary, width: width), action) }
}

func menu(_ title: String, symbol: String, _ entries: [MenuEntry]) -> Element {
    Element(Press.self) { $0.look = Press.Look(title: title, symbol: symbol, style: .plain, color: Ink.title, menu: entries) }
}

/// Any content as one button.
func tappable(_ content: Element, says: String, help: String, _ action: @escaping () -> Void) -> Element {
    Element(Area.self) {
        $0.content.set([content])
        ($0.action, $0.says, $0.help) = (action, says, help)
    }
}

final class Area: Control {
    let content = Stack(frame: .zero)
    fileprivate var action: () -> Void = {}
    fileprivate var says = "", help = ""
    override var fills: Bool { true }
    override func size(in width: CGFloat) -> NSSize { content.size(in: width) }
    override func arrange() {
        super.arrange()
        if content.superview == nil { addSubview(content) }
        content.frame = bounds
        content.arrange()
    }
    override func press() { action() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { says }
    override func accessibilityHelp() -> String? { help }
    override func accessibilityChildren() -> [Any]? { [] }
}

/// A small box that opens a menu with some choices.
func popup<T: Equatable>(_ name: String, _ choices: [(title: String, value: T)], _ selected: T, lineBefore: T? = nil, small: Bool = false, enabled: Bool = true, _ choose: @escaping (T) -> Void) -> Element {
    Element(Popup.self) {
        $0.titles = choices.map(\.title)
        $0.current = choices.first { $0.value == selected }?.title ?? ""
        $0.entries = choices.flatMap { choice -> [MenuEntry] in
            (choice.value == lineBefore ? [.line] : []) + [.item(choice.title, isOn: choice.value == selected) { choose(choice.value) }]
        }
        ($0.name, $0.isSmall, $0.isEnabled) = (name, small, enabled)
    }
}

final class Popup: Control {
    fileprivate var titles: [String] = [], entries: [MenuEntry] = []
    fileprivate var current = "", name = ""
    fileprivate var isSmall = false
    private var face: Face { isSmall ? .small : .body }
    override var actsAtOnce: Bool { true }

    override func size(in width: CGFloat) -> NSSize {
        return NSSize(width: (titles.map(face.width).max() ?? 0) + (isSmall ? 40 : 48), height: isSmall ? 20 : 24)
    }
    override func draw(_ dirtyRect: NSRect) {
        (isEnabled ? Ink.button : Ink.disabled).setFill()
        shape.fill()
        let color = isEnabled ? Ink.text : Ink.tertiary
        face.draw(current, color, x: isSmall ? 10 : 12, in: bounds)
        Sign(name: "chevron.up.chevron.down", face: Face(size: isSmall ? 9 : 10, weight: .medium), color: color).draw(in: NSRect(x: bounds.maxX - 17, y: 0, width: 12, height: bounds.height))
    }
    override func press() { MenuEntry.open(entries, below: self, covering: true) }
    override func keyDown(with event: NSEvent) {
        if [125, 126].contains(event.keyCode) { act(press) } else { super.keyDown(with: event) }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityValue() -> Any? { current }
    override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }
}

// MARK: On and off

func toggle(_ name: String, showsName: Bool = true, box: Bool = false, _ isOn: Bool, _ change: @escaping (Bool) -> Void) -> Element {
    Element(Toggle.self) {
        ($0.name, $0.showsName, $0.isBox, $0.change) = (name, showsName, box, change)
        $0.show(isOn)
    }
}

/// A switch, or a small box with a check mark.
final class Toggle: Control {
    fileprivate var name = ""
    fileprivate var showsName = true, isBox = false
    fileprivate var change: (Bool) -> Void = { _ in }
    private var isOn = false
    /// Where the knob is, from 0 to 1.
    private var place: CGFloat = 0
    private var timer: Timer?

    fileprivate func show(_ new: Bool) {
        guard new != isOn || window == nil else { return }
        isOn = new
        timer?.invalidate()
        guard let window, window.isVisible, !isBox, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return place = new ? 1 : 0 }
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { timer in
            let isDone = MainActor.assumeIsolated { [weak self] in
                guard let self else { return true }
                place = min(max(place + (isOn ? 0.15 : -0.15), 0), 1)
                needsDisplay = true
                return place == (isOn ? 1 : 0)
            }
            if isDone { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private var control: NSRect {
        let size = isBox ? NSSize(width: 16, height: 16) : NSSize(width: 36, height: 16)
        return NSRect(x: isBox ? 0 : bounds.maxX - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
    override var shape: NSBezierPath { NSBezierPath(roundedRect: control, xRadius: isBox ? 5 : 8, yRadius: isBox ? 5 : 8) }
    override var target: NSRect { isBox ? bounds : control.insetBy(dx: -3, dy: -3) }

    override func size(in width: CGFloat) -> NSSize {
        let name = showsName ? Face.callout.width(name) + (isBox ? 6 : 8) : 0
        return NSSize(width: name + control.width, height: showsName ? max(Face.callout.line, 16) : 16)
    }
    override func draw(_ dirtyRect: NSRect) {
        let control = control
        if showsName {
            Face.callout.draw(name, Ink.text, x: isBox ? control.maxX + 6 : 0, in: bounds)
        }
        let isBlue = isOn && isActive
        (isBlue ? Ink.accent : isBox ? Ink.box : Ink.track).setFill()
        shape.fill()
        if isPressed { Ink.button.setFill(); shape.fill() }
        if isBox {
            if isOn { Sign(name: "checkmark", face: Face(size: 10, weight: .bold), color: isBlue ? Ink.white : Ink.text).draw(in: control) }
        } else {
            let knob = NSRect(x: control.minX + 1.5 + place * (control.width - 24), y: control.minY + 1.5, width: 21, height: 13)
            Ink.white.setFill()
            NSBezierPath(roundedRect: knob, xRadius: 6.5, yRadius: 6.5).fill()
            Ink.edge.setStroke()
            NSBezierPath(roundedRect: knob, xRadius: 6.5, yRadius: 6.5).stroke()
        }
    }
    override func press() { change(!isOn) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { isBox ? nil : .switch }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }
}

// MARK: Numbers

/// Number fields for a duration: days, hours and minutes for a week, hours and minutes for five hours.
/// Each number can be typed, or changed with the small buttons or the up and down arrow keys.
func durationField(_ kind: LimitKind, _ minutes: Int, small: Bool = false, _ set: @escaping (Int) -> Void) -> Element {
    let parts = DurationParts(minutes: minutes)
    func field(_ name: String, _ unit: String, _ top: Int, _ value: Int, _ size: Int, _ change: @escaping (Int) -> DurationParts) -> Element {
        row(2) { numberField(name, unit, top, value, small: small, step: { set(DurationParts.stepped(minutes, by: $0 * size, limitedTo: kind)) }) { set(change($0).total(limitedTo: kind)) } }
    }
    return row(5) {
        if kind == .weekly { field("Days", "d", 7, parts.days, 1440) { DurationParts(days: $0, hours: parts.hours, minutes: parts.minutes) } }
        field("Hours", "h", kind == .weekly ? 23 : 5, parts.hours, 60) { DurationParts(days: parts.days, hours: $0, minutes: parts.minutes) }
        field("Minutes", "min", 59, parts.minutes, 1) { DurationParts(days: parts.days, hours: parts.hours, minutes: $0) }
    }
}

/// The field, its two small buttons, and the unit. `step` is called with 1 or -1.
/// `finish` is for a number that counts only when it is complete: called when the user presses Return or leaves the field.
@Elements func numberField(_ name: String, _ unit: String, _ top: Int, _ value: Int, small: Bool = false, takesFocus: Bool = false,
                           step: @escaping (Int) -> Void, finish: @escaping () -> Void = {}, set: @escaping (Int) -> Void) -> [Element] {
    Element(NumberField.self) {
        ($0.name, $0.top, $0.isSmall, $0.takesFocus) = (name, top, small, takesFocus)
        ($0.set, $0.step, $0.finish) = (set, step, finish)
        $0.show(value)
    }
    Element(Stepper.self) { ($0.name, $0.value, $0.isSmall, $0.step) = (name, value, small, step) }
    text(unit, .callout, Ink.secondary, keeps: true)
}

/// Takes only digits, so it needs no text view of macOS.
final class NumberField: Part {
    fileprivate var name = "", top = 0, isSmall = false, takesFocus = false
    fileprivate var set: (Int) -> Void = { _ in }, step: (Int) -> Void = { _ in }, finish: () -> Void = {}
    private var value = 0
    /// What is in the field. It can be empty for a moment while the user types.
    private(set) var text = "0"
    /// Typing then replaces the number instead of adding to it.
    private var isSelected = false
    /// The click that brings the cursor here selects the number. macOS moves the cursor before it reports the click.
    private var isNew = false
    /// The place of the cursor.
    private var cursor = 0
    private var showsCursor = true
    private var timer: Timer?
    var isFocused: Bool { window?.firstResponder === self }

    fileprivate func show(_ new: Int) {
        value = new
        if !isFocused || (Int(text) ?? 0) != new { (text, cursor) = (String(new), String(new).count) }
    }

    override func size(in width: CGFloat) -> NSSize { NSSize(width: 32, height: isSmall ? 26 : 26) }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if takesFocus, window != nil { window?.makeFirstResponder(self) }
        if window == nil { timer?.invalidate() }
    }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingMaskBounds: NSRect { bounds }
    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: -0.5, dy: -0.5), xRadius: 6, yRadius: 6) }
    override func drawFocusRingMask() { shape.fill() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    override func becomeFirstResponder() -> Bool {
        (text, isSelected, isNew, showsCursor) = (String(value), true, true, true)
        let timer = Timer(timeInterval: 0.55, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.showsCursor.toggle(); self?.needsDisplay = true }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool {
        timer?.invalidate()
        isSelected = false
        // Whoever moves the cursor draws the new order afterwards. The fields must not change their places before the cursor has arrived.
        finish()
        (text, needsDisplay) = (String(value), true)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        if !isFocused { focus(self) }
        guard !isNew else { return isNew = false }
        let x = convert(event.locationInWindow, from: nil).x
        cursor = (0...text.count).min { abs(place($0) - x) < abs(place($1) - x) } ?? 0
        (isSelected, showsCursor, needsDisplay) = (event.clickCount > 1, true, true)
    }

    // MARK: Keys

    /// Only typing comes here. A value that changes from outside must never be written back.
    private func type(_ new: String, cursor place: Int) {
        let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(4)), number = min(Int(digits) ?? 0, top)
        text = digits.isEmpty ? "" : String(number)
        (cursor, isSelected, showsCursor, needsDisplay) = (min(max(place, 0), text.count), false, true, true)
        if number != value { act { set(number) } }
        setAccessibilityValue(text)
    }
    private func replace(_ before: Int, _ after: Int, with new: String) {
        if isSelected { return type(new, cursor: new.count) }
        let start = max(cursor - before, 0), end = min(cursor + after, text.count)
        type(text.prefix(start) + new + text.dropFirst(end), cursor: start + new.count)
    }
    private func move(to place: Int) { (cursor, isSelected, showsCursor, needsDisplay) = (min(max(place, 0), text.count), false, true, true) }
    private func change(_ by: Int) { act { step(by) } }

    override func keyDown(with event: NSEvent) { isNew = false; interpretKeyEvents([event]) }
    override func insertText(_ insertString: Any) { if let new = insertString as? String, new.contains(where: \.isNumber) { replace(0, 0, with: new) } }
    override func deleteBackward(_ sender: Any?) { replace(1, 0, with: "") }
    override func deleteForward(_ sender: Any?) { replace(0, 1, with: "") }
    override func moveUp(_ sender: Any?) { change(1) }
    override func moveDown(_ sender: Any?) { change(-1) }
    override func moveLeft(_ sender: Any?) { move(to: isSelected ? 0 : cursor - 1) }
    override func moveRight(_ sender: Any?) { move(to: isSelected ? text.count : cursor + 1) }
    override func moveToBeginningOfLine(_ sender: Any?) { move(to: 0) }
    override func moveToEndOfLine(_ sender: Any?) { move(to: text.count) }
    override func selectAll(_ sender: Any?) { (isSelected, needsDisplay) = (true, true) }
    /// Return and Enter. They finish the number, and do not also stop an alarm that rings.
    override func insertNewline(_ sender: Any?) { focus(nil) }
    override func insertTab(_ sender: Any?) { act { window?.selectNextKeyView(self) } }
    override func insertBacktab(_ sender: Any?) { act { window?.selectPreviousKeyView(self) } }
    private func focus(_ view: NSView?) { act { window?.makeFirstResponder(view) } }
    @objc func copy(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    @objc func cut(_ sender: Any?) { copy(sender); type("", cursor: 0) }
    @objc func paste(_ sender: Any?) { if let new = NSPasteboard.general.string(forType: .string) { insertText(new) } }

    // MARK: Picture

    /// The x of the cursor before this digit.
    private func place(_ index: Int) -> CGFloat {
        bounds.maxX - 7 - Face.callout.width(text) + Face.callout.width(String(text.prefix(index)))
    }
    override func draw(_ dirtyRect: NSRect) {
        Ink.field.setFill()
        shape.fill()
        Ink.edge.setStroke()
        shape.stroke()
        let line: CGFloat = 16, y = ((bounds.height - line) / 2).rounded(), start = place(0)
        if isFocused, isSelected {
            Ink.selection.setFill()
            NSRect(x: start, y: y, width: max(place(text.count) - start, 1), height: line).fill()
        }
        Face.callout.draw(text, Ink.text, x: start, in: bounds)
        if isFocused, !isSelected, showsCursor { Ink.accent.setFill(); NSRect(x: place(cursor), y: y, width: 1.5, height: line).fill() }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityValue() -> Any? { text }
    override func setAccessibilityValue(_ new: Any?) {
        if let new = new as? String, new != text { type(new, cursor: new.count) }
        NSAccessibility.post(element: self, notification: .valueChanged)
    }
    override func isAccessibilityFocused() -> Bool { isFocused }
    override func setAccessibilityFocused(_ focused: Bool) { if focused { focus(self) } }
}

/// Two small buttons, one above the other. They repeat while the mouse button is down.
final class Stepper: Part {
    fileprivate var name = "", value = 0, isSmall = false
    fileprivate var step: (Int) -> Void = { _ in }
    private var direction = 0
    private var timer: Timer?

    override func size(in width: CGFloat) -> NSSize { isSmall ? NSSize(width: 17, height: 20) : NSSize(width: 20, height: 24) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
        direction = convert(event.locationInWindow, from: nil).y < bounds.midY ? 1 : -1
        change()
        wait(0.4)
    }
    override func mouseUp(with event: NSEvent) { stop() }
    override func viewDidMoveToWindow() { if window == nil { stop() } }
    private func change() { act { step(direction) } }
    private func stop() {
        timer?.invalidate()
        (timer, direction, needsDisplay) = (nil, 0, true)
    }
    private func wait(_ time: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: time, repeats: false) { _ in
            MainActor.assumeIsolated { [weak self] in
                guard let self, NSEvent.pressedMouseButtons & 1 == 1 else { return }
                change()
                wait(0.08)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func draw(_ dirtyRect: NSRect) {
        Ink.button.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        let half = bounds.height / 2
        if direction != 0 { NSBezierPath(roundedRect: NSRect(x: 0, y: direction > 0 ? 0 : half, width: bounds.width, height: half), xRadius: 5, yRadius: 5).fill() }
        for (name, y) in [("chevron.up", 0.5), ("chevron.down", half - 0.5)] {
            Sign(name: name, face: Face(size: isSmall ? 10.5 : 12.5, weight: .semibold), color: Ink.secondary).draw(in: NSRect(x: 0, y: y, width: bounds.width, height: half))
        }
        Ink.line.setFill()
        NSRect(x: 3, y: half - 0.5, width: bounds.width - 6, height: 1).fill()
    }

    override func isAccessibilityElement() -> Bool { true }
    override func isAccessibilityEnabled() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .incrementor }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityValue() -> Any? { value }
    override func accessibilityPerformIncrement() -> Bool { act { step(1) }; return true }
    override func accessibilityPerformDecrement() -> Bool { act { step(-1) }; return true }
}

// MARK: Text and dates. They need views of macOS, which exist only while a form is open.

/// `lines`: how high the field can grow. After that, it scrolls.
func textField(_ placeholder: String, _ string: String, lines: Int = 1, _ change: @escaping (String) -> Void) -> Element {
    Element(TextField.self) {
        ($0.placeholder, $0.lines, $0.change) = (placeholder, lines, change)
        $0.show(string)
    }
}

final class TextField: Part, NSTextViewDelegate, NSLayoutManagerDelegate {
    fileprivate var placeholder = "", lines = 1
    fileprivate var change: (String) -> Void = { _ in }
    private let area = NSScrollView(), undo = UndoManager()
    let editor = Editor(usingTextLayoutManager: false)
    private let inset = NSSize(width: 7, height: 4)

    required init(frame: NSRect) {
        super.init(frame: frame)
        editor.delegate = self
        editor.layoutManager?.delegate = self
        (editor.isRichText, editor.drawsBackground, editor.allowsUndo, editor.importsGraphics) = (false, false, true, false)
        (editor.isAutomaticQuoteSubstitutionEnabled, editor.isAutomaticDashSubstitutionEnabled, editor.isAutomaticTextReplacementEnabled) = (false, false, false)
        (editor.font, editor.textColor, editor.insertionPointColor) = (Face.callout.font, Ink.text, Ink.accent)
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = .zero
        (editor.minSize, editor.maxSize, editor.isVerticallyResizable) = (.zero, NSSize(width: 1e6, height: 1e6), true)
        (area.drawsBackground, area.documentView, area.verticalScrollElasticity, area.horizontalScrollElasticity) = (false, editor, .none, .none)
        addSubview(area)
        // Undo and redo do not tell the delegate, and the other text would stay saved.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(textDidChange), name: name, object: undo)
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    fileprivate func show(_ string: String) {
        editor.setAccessibilityLabel(placeholder)
        if editor.string != string { editor.string = string }
    }

    /// The lines are as high as in every other text.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>, in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        baselineOffset.pointee += (Face.callout.line - rect.pointee.height) / 2
        (rect.pointee.size.height, used.pointee.size.height) = (Face.callout.line, Face.callout.line)
        return true
    }

    override var fills: Bool { true }
    override func size(in width: CGFloat) -> NSSize {
        let line = Face.callout.line
        guard lines > 1, width.isFinite else { return NSSize(width: 60, height: line + 2 * inset.height) }
        return NSSize(width: width, height: min(max((height(in: width - 2 * inset.width) / line).rounded(), 1), CGFloat(lines)) * line + 2 * inset.height)
    }
    private func height(in width: CGFloat) -> CGFloat {
        guard let container = editor.textContainer, let layout = editor.layoutManager else { return 0 }
        (container.widthTracksTextView, container.size) = (false, NSSize(width: width, height: 1e6))
        layout.ensureLayout(for: container)
        return max(layout.usedRect(for: container).height, layout.extraLineFragmentRect.maxY)
    }

    override func arrange() {
        super.arrange()
        let inner = bounds.insetBy(dx: inset.width, dy: inset.height)
        area.frame = inner
        if lines == 1 {
            // A long name moves sideways.
            editor.isHorizontallyResizable = true
            editor.textContainer?.widthTracksTextView = false
            editor.textContainer?.size = NSSize(width: 1e6, height: 1e6)
            editor.minSize = inner.size
            editor.sizeToFit()
        } else {
            let height = height(in: inner.width)
            editor.frame = NSRect(x: 0, y: 0, width: inner.width, height: max(height, inner.height))
            area.hasVerticalScroller = height > inner.height + 1
            if height <= inner.height + 1 { editor.scroll(.zero) } else if window?.firstResponder === editor { editor.scrollRangeToVisible(editor.selectedRange()) }
        }
    }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: -0.5, dy: -0.5), xRadius: 6, yRadius: 6) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }
    override func draw(_ dirtyRect: NSRect) {
        Ink.field.setFill()
        shape.fill()
        Ink.edge.setStroke()
        shape.stroke()
        if window?.firstResponder === editor, isActive {
            Ink.accent.withAlphaComponent(0.5).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: -1, dy: -1), xRadius: 7, yRadius: 7)
            ring.lineWidth = 3
            ring.stroke()
        }
        if editor.string.isEmpty { Face.callout.draw(placeholder, Ink.tertiary, x: inset.width, in: NSRect(x: 0, y: inset.height, width: bounds.width, height: Face.callout.line)) }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
    override func mouseDown(with event: NSEvent) { act { window?.makeFirstResponder(editor) } }

    @objc func textDidChange(_ notification: Notification) {
        needsDisplay = true
        act { change(editor.string) }
        // The field can be at the lower edge of the panel, and grow out of view while the user types.
        if lines > 1 { scrollToVisible(bounds) }
    }
    func undoManager(for view: NSTextView) -> UndoManager? { undo }
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertTab), #selector(insertBacktab):
            if selector == #selector(insertTab) { window?.selectNextKeyView(editor) } else { window?.selectPreviousKeyView(editor) }
        // The name has one line.
        case #selector(insertNewline) where lines == 1, #selector(insertNewlineIgnoringFieldEditor) where lines == 1: editor.selectAll(nil)
        case #selector(cancelOperation): nextResponder?.tryToPerform(selector, with: nil)
        default: return false
        }
        return true
    }

    final class Editor: NSTextView {
        override func becomeFirstResponder() -> Bool { redraw(super.becomeFirstResponder()) }
        override func resignFirstResponder() -> Bool { redraw(super.resignFirstResponder()) }
        private func redraw(_ result: Bool) -> Bool {
            DispatchQueue.main.async { [weak self] in self?.enclosingScrollView?.superview?.needsDisplay = true }
            return result
        }
        override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
    }
}

func dateField(_ name: String, _ date: Date, showsDay: Bool, _ change: @escaping (Date) -> Void) -> Element {
    Element(DateField.self) {
        $0.change = change
        $0.picker.datePickerElements = showsDay ? [.yearMonthDay, .hourMinute] : .hourMinute
        $0.picker.setAccessibilityLabel(name)
        if $0.picker.dateValue != date { $0.picker.dateValue = date }
    }
}

final class DateField: Part {
    fileprivate var change: (Date) -> Void = { _ in }
    let picker = NSDatePicker()
    required init(frame: NSRect) {
        super.init(frame: frame)
        (picker.datePickerStyle, picker.font) = (.textFieldAndStepper, Face.body.font)
        (picker.target, picker.action) = (self, #selector(changed))
        addSubview(picker)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    /// Its shadow and its outer edge do not count.
    override func size(in width: CGFloat) -> NSSize { picker.alignmentRect(forFrame: NSRect(origin: .zero, size: picker.fittingSize)).size }
    override func arrange() { super.arrange(); picker.frame = picker.frame(forAlignmentRect: bounds) }
    @objc private func changed() { let date = picker.dateValue; act { change(date) } }
}
