import AppKit
import Observation

// LimitBell draws the controls of its panel and its small windows itself. Those of AppKit and SwiftUI need several megabytes for each kind,
// and macOS keeps that memory until the app ends.

/// The colours, all in the colour space of the windows. Then macOS does not have to load tables to convert them.
enum Ink {
    static let text = pair(.white(0.85), .black(0.85)), title = pair(.white(1), .black(0.9))
    static let secondary = increasesContrast ? pair(.white(0.75), .black(0.72)) : pair(.white(0.55), .black(0.5))
    static let tertiary = increasesContrast ? secondary : pair(.white(0.27), .black(0.27))
    static let card = pair(.white(0.04), .black(0.04)), form = pair(.white(0.05), .black(0.05))
    static let button = pair(.white(0.08), .black(0.075)), disabled = pair(.white(0.04), .black(0.04))
    static let track = pair(.white(0.1), .black(0.1)), box = pair(.white(0.14), .black(0.14)), line = pair(.white(0.1), .black(0.1))
    static let bar = pair(.white(0.08), .black(0.06)), full = pair(.gray, .gray)
    static let field = pair(.black(0.42), .white(1)), edge = pair(.white(0.09), .black(0.15))
    static let window = pair(.hex(0x1E1E1E), .white(1)), windowEdge = pair(.white(0.12), .black(0.1))
    static let orange = pair(.hex(0xFF9230), .hex(0xFF8D28)), red = pair(.hex(0xFF4245), .hex(0xFF383C)), alarm = pair(.hex(0xFF9230, 0.2), .hex(0xFF8D28, 0.2))
    static let green = pair(.hex(0x30D158), .hex(0x34C759)), indigo = pair(.hex(0x6D7CFF), .hex(0x6155F5)), blue = pair(.hex(0x0091FF), .hex(0x0088FF))
    static let link = pair(.hex(0x419CFF), .hex(0x0068DA)), white = NSColor.white(1)
    /// The one that the user has chosen in the settings of macOS.
    static var accent: NSColor { NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? blue }
    static var selection: NSColor { NSColor.selectedTextBackgroundColor.usingColorSpace(.sRGB) ?? blue }

    private static var increasesContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    private static func pair(_ dark: NSColor, _ light: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

nonisolated private extension NSColor {
    static func hex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: alpha)
    }
    static func white(_ alpha: CGFloat) -> NSColor { hex(0xFFFFFF, alpha) }
    static func black(_ alpha: CGFloat) -> NSColor { hex(0, alpha) }
    static var gray: NSColor { hex(0xAAAAAA) }
}

/// The text sizes of macOS.
struct Face: Equatable {
    var size: CGFloat
    var weight = NSFont.Weight.regular
    /// Text without a size of its own keeps its height in every language.
    var isPlain = false
    static let body = Face(size: 13, isPlain: true), headline = Face(size: 13, weight: .bold), callout = Face(size: 12), small = Face(size: 11), caption = Face(size: 10)
    static let title2 = Face(size: 17)
    func weight(_ weight: NSFont.Weight) -> Face { Face(size: size, weight: weight, isPlain: isPlain) }
    /// All digits have the same width, so that numbers do not move when they change.
    var font: NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }
    /// The height of a line. Like macOS, it leaves more space if the user reads a language with tall letters, because names can have them.
    var line: CGFloat { Self.hasTallLines && !isPlain ? (size * 1.44).rounded(.up) : (size * 1.23).rounded() }
    private static let hasTallLines = Locale.preferredLanguages.contains {
        let script = Locale.Language(identifier: Locale.Language(identifier: $0).maximalIdentifier).script?.identifier ?? "Latn"
        return ["Arab", "Beng", "Deva", "Gujr", "Guru", "Khmr", "Knda", "Laoo", "Mlym", "Mymr", "Orya", "Sinh", "Taml", "Telu", "Thai", "Tibt"].contains(script)
    }

    func width(_ string: String) -> CGFloat { (string as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
    /// One line, with its capital letters in the middle of the height.
    func draw(_ string: String, _ color: NSColor, x: CGFloat, in rect: NSRect) {
        let font = font
        (string as NSString).draw(at: NSPoint(x: x, y: rect.midY + font.capHeight / 2 - font.ascender.rounded()), withAttributes: [.font: font, .foregroundColor: color])
    }
}

/// A view that knows how large it wants to be. There are no layout constraints.
class Part: NSView {
    required override init(frame: NSRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    /// The windows of LimitBell can lie above another active app. A click counts at once.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The size that it takes when it gets this width. With `.infinity`, the size without a limit.
    func size(in width: CGFloat) -> NSSize { .zero }
    /// Takes the space that is left in a row.
    var fills: Bool { false }
    /// Gives way when there is not enough space.
    var shrinks: Bool { false }
    /// Places what is inside, after its own frame is set.
    func arrange() { needsDisplay = true }

    /// Controls are blue only in the window that the user works in.
    var isActive: Bool { window?.isKeyWindow ?? false }
    private var host: Host? {
        var view: NSView? = self
        while let next = view, !(next is Host) { view = next.superview }
        return view as? Host
    }
    /// The next key or click must already meet the new state.
    func act(_ action: () -> Void) {
        let host = host
        action()
        host?.renderIfNeeded()
    }
}

/// The description of a part. The same description gives the same part again, so that the cursor and a pressed button stay where they are.
struct Element {
    fileprivate let kind: ObjectIdentifier
    fileprivate var id: AnyHashable?
    fileprivate let make: () -> Part
    fileprivate var update: (Part) -> Void

    init<P: Part>(_ type: P.Type, _ update: @escaping (P) -> Void) {
        kind = ObjectIdentifier(type)
        make = { type.init(frame: .zero) }
        self.update = { update($0 as! P) }
    }

    /// Keeps the part when others come or go around it.
    func id(_ id: some Hashable) -> Element {
        var element = self
        element.id = AnyHashable(id)
        return element
    }

    /// The text that appears under the pointer. VoiceOver reads it too.
    func help(_ text: String) -> Element { adding { if $0.toolTip != text { $0.toolTip = text } } }
    /// What VoiceOver says.
    func says(_ label: String, help: String? = nil) -> Element {
        adding { part in
            part.setAccessibilityElement(true)
            part.setAccessibilityLabel(label)
            if let help { part.setAccessibilityHelp(help) }
        }
    }
    func silent() -> Element { adding { $0.setAccessibilityElement(false) } }

    private func adding(_ change: @escaping (Part) -> Void) -> Element {
        var element = self
        let old = update
        element.update = { old($0); change($0) }
        return element
    }
}

@resultBuilder enum Elements {
    static func buildExpression(_ element: Element) -> [Element] { [element] }
    static func buildExpression(_ elements: [Element]) -> [Element] { elements }
    static func buildBlock(_ parts: [Element]...) -> [Element] { parts.flatMap(\.self) }
    static func buildOptional(_ part: [Element]?) -> [Element] { part ?? [] }
    static func buildEither(first part: [Element]) -> [Element] { part }
    static func buildEither(second part: [Element]) -> [Element] { part }
    static func buildArray(_ parts: [[Element]]) -> [Element] { parts.flatMap(\.self) }
}

// MARK: Layout

/// How a row or a column looks.
struct Box {
    var fill: NSColor?
    var radius: CGFloat = 0
    var padding = NSEdgeInsets()
    var width: CGFloat?
    /// As wide as possible.
    var fills = false
    var trailing = false
    /// Only as wide as the widest part. The others get the same width.
    var hugs = false
    init(fill: NSColor? = nil, radius: CGFloat = 0, padding: CGFloat = 0, horizontal: CGFloat = 0, top: CGFloat = 0, bottom: CGFloat = 0, width: CGFloat? = nil, fills: Bool = false, trailing: Bool = false, hugs: Bool = false) {
        self.hugs = hugs
        (self.fill, self.radius, self.width, self.fills, self.trailing) = (fill, radius, width, fills, trailing)
        self.padding = NSEdgeInsets(top: padding + top, left: padding + horizontal, bottom: padding + bottom, right: padding + horizontal)
    }
}

func row(_ spacing: CGFloat = 8, _ box: Box = Box(), @Elements _ content: () -> [Element]) -> Element { stack(.row, spacing, box, content()) }
func column(_ spacing: CGFloat, _ box: Box = Box(), @Elements _ content: () -> [Element]) -> Element { stack(.column, spacing, box, content()) }
/// Three in a row.
func grid(_ content: [Element]) -> Element { stack(.grid, 8, Box(fills: true), content) }
/// Without a number, the parts beside it can come as close as other parts of the row.
func space(_ least: CGFloat = -8, grows: Bool = true) -> Element { Element(Space.self) { ($0.least, $0.grows) = (least, grows) } }

private func stack(_ axis: Stack.Axis, _ spacing: CGFloat, _ box: Box, _ content: [Element]) -> Element {
    Element(Stack.self) {
        ($0.axis, $0.spacing, $0.box) = (axis, spacing, box)
        $0.set(content)
    }
}

final class Space: Part {
    var least: CGFloat = 0
    fileprivate var grows = true
    override var fills: Bool { grows }
    override func size(in width: CGFloat) -> NSSize { NSSize(width: least, height: 0) }
}

/// A row, a column, or a grid with three columns.
final class Stack: Part {
    enum Axis { case row, column, grid }
    var axis = Axis.column
    var spacing: CGFloat = 0
    var box = Box()
    private struct Key: Hashable {
        let kind: ObjectIdentifier, id: AnyHashable
    }
    private var parts: [(key: Key, part: Part)] = []
    var children: [Part] { parts.map(\.part) }

    func set(_ elements: [Element]) {
        var old = Dictionary(uniqueKeysWithValues: parts.map { ($0.key, $0.part) }), counts: [ObjectIdentifier: Int] = [:], keys: Set<Key> = []
        parts = elements.map { element in
            let count = counts[element.kind, default: 0]
            if element.id == nil { counts[element.kind] = count + 1 }
            var key = Key(kind: element.kind, id: element.id ?? AnyHashable(count))
            while !keys.insert(key).inserted { key = Key(kind: element.kind, id: AnyHashable([key.id, AnyHashable("again")])) }
            let part = old.removeValue(forKey: key) ?? element.make()
            element.update(part)
            return (key, part)
        }
        for part in old.values { part.removeFromSuperview() }
        for part in children where part.superview !== self { addSubview(part) }
        // In the order of reading, also for VoiceOver. This moves nothing out of the window, so the cursor stays.
        if subviews != children { subviews = children }
    }

    override var fills: Bool { box.fills || box.width == nil && !box.hugs && parts.contains { $0.part.fills } }
    override var shrinks: Bool { box.width == nil && parts.contains { $0.part.shrinks } }
    override func size(in width: CGFloat) -> NSSize { place(in: width).size }
    override func arrange() {
        super.arrange()
        for (part, frame) in zip(children, place(in: bounds.width).frames) {
            // On whole pixels, so that text and lines are sharp.
            part.frame = backingAlignedRect(frame, options: .alignAllEdgesNearest)
            part.arrange()
        }
    }

    private func place(in offered: CGFloat) -> (frames: [NSRect], size: NSSize) {
        let outer = box.width ?? offered
        let inner = box.hugs ? children.map { $0.size(in: .infinity).width }.max() ?? 0 : outer - box.padding.left - box.padding.right
        var frames: [NSRect] = [], width: CGFloat = 0, height: CGFloat = 0
        switch axis {
        case .row:
            let sizes = widths(in: inner)
            height = sizes.map(\.height).max() ?? 0
            for size in sizes {
                frames.append(NSRect(x: width, y: (height - size.height) / 2, width: size.width, height: size.height))
                width += size.width + spacing
            }
            width = max(width - spacing, 0)
        case .column:
            for part in children {
                var size = part.size(in: inner)
                if part.fills, inner.isFinite { size.width = inner }
                frames.append(NSRect(origin: NSPoint(x: 0, y: height), size: size))
                (width, height) = (max(width, size.width), height + size.height + spacing)
            }
            height = max(height - spacing, 0)
        case .grid:
            let column = (inner - 2 * spacing) / 3, between: CGFloat = 6
            for start in stride(from: 0, to: parts.count, by: 3) {
                let sizes = children[start..<min(start + 3, parts.count)].map { $0.size(in: column) }, most = sizes.map(\.height).max() ?? 0
                for (i, size) in sizes.enumerated() {
                    frames.append(NSRect(x: CGFloat(i) * (column + spacing), y: height + (most - size.height) / 2, width: size.width, height: size.height))
                }
                height += most + between
            }
            (width, height) = (inner, max(height - between, 0))
        }
        if inner.isFinite, fills || box.width != nil { width = inner }
        if box.trailing { for i in frames.indices { frames[i].origin.x = width - frames[i].width } }
        return (frames.map { $0.offsetBy(dx: box.padding.left, dy: box.padding.top) },
                NSSize(width: width + box.padding.left + box.padding.right, height: height + box.padding.top + box.padding.bottom))
    }

    /// Spaces and bars share what is left. If it is not enough, long texts share the lack.
    private func widths(in inner: CGFloat) -> [NSSize] {
        var sizes = children.map { $0.size(in: .infinity) }
        var left = inner - sizes.map(\.width).reduce(spacing * CGFloat(max(parts.count - 1, 0)), +)
        guard inner.isFinite else { return sizes }
        func set(_ i: Int, _ width: CGFloat) {
            sizes[i] = children[i].size(in: width)
            if children[i].fills { sizes[i].width = width }
        }
        let filling = children.indices.filter { children[$0].fills }
        if left >= 0 {
            for i in filling { set(i, sizes[i].width + left / CGFloat(filling.count)) }
        } else {
            let list = children.indices.filter { children[$0].shrinks }.sorted { sizes[$0].width < sizes[$1].width }
            left += list.map { sizes[$0].width }.reduce(0, +)
            for (n, i) in list.enumerated() {
                let width = max(min(sizes[i].width, left / CGFloat(list.count - n)), 0)
                left -= width
                set(i, width)
            }
            // A text that wraps can be narrower than its place.
            let rest = inner - sizes.map(\.width).reduce(spacing * CGFloat(max(parts.count - 1, 0)), +)
            if rest > 0 { for i in filling { sizes[i].width += rest / CGFloat(filling.count) } }
        }
        return sizes
    }

    /// How much is above a part, for one whose height depends on it.
    fileprivate func height(above part: Part, in width: CGFloat) -> CGFloat {
        parts.prefix { $0.part !== part }.reduce(0) { $0 + $1.part.size(in: width).height + spacing }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let fill = box.fill else { return }
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: box.radius, yRadius: box.radius).fill()
    }
}

/// Scrolls if its content is higher than the limit. Without a need, there is no scroll view, because it costs memory.
func scroll(_ limit: @escaping (_ above: CGFloat) -> CGFloat, flashes: Bool = false, _ content: Element) -> Element {
    Element(Scroll.self) {
        ($0.limit, $0.flashes) = (limit, flashes)
        $0.content.set([content])
    }
}

final class Scroll: Part {
    fileprivate var limit: (CGFloat) -> CGFloat = { _ in .infinity }
    /// Shows for a moment that there is more.
    fileprivate var flashes = false
    let content = Stack(frame: .zero)
    private(set) var area: NSScrollView?

    override var fills: Bool { true }
    override func size(in width: CGFloat) -> NSSize {
        let above = (superview as? Stack)?.height(above: self, in: width) ?? 0
        let size = content.size(in: width)
        return NSSize(width: width.isFinite ? width : size.width, height: min(size.height, limit(above)))
    }

    override func arrange() {
        let height = content.size(in: bounds.width).height, isTooHigh = height > bounds.height + 0.5
        let focus = window?.firstResponder as? NSView, keepsFocus = focus?.isDescendant(of: self) ?? false
        if isTooHigh, area == nil {
            let area = NSScrollView(frame: bounds)
            (area.drawsBackground, area.hasVerticalScroller, area.autohidesScrollers) = (false, true, true)
            area.documentView = content
            addSubview(area)
            self.area = area
            if flashes { DispatchQueue.main.async { area.flashScrollers() } }
        } else if area == nil, content.superview !== self {
            addSubview(content)
        }
        area?.frame = bounds
        area?.verticalScrollElasticity = isTooHigh ? .automatic : .none
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        content.arrange()
        if keepsFocus, window?.firstResponder !== focus { window?.makeFirstResponder(focus) }
    }
}

/// The content of a window. It draws itself again when something changes that it has read.
final class Host: NSView {
    private let root = Stack(frame: .zero)
    var content: () -> Element
    let width: CGFloat
    /// The window follows the size of the content.
    var onResize: (NSSize) -> Void = { _ in }
    var onClick: (() -> Void)?
    var fill: NSColor?, edge: NSColor?
    var radius: CGFloat = 0
    private var isWaiting = false, isRendering = false
    /// A window that is closed must not draw any more.
    private var isOver = false

    init(width: CGFloat, content: @escaping () -> Element) {
        (self.width, self.content) = (width, content)
        super.init(frame: .zero)
        addSubview(root)
        (wantsLayer, canDrawSubviewsIntoLayer) = (true, true)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    /// As in `Part`.
    func act(_ action: () -> Void) {
        action()
        renderIfNeeded()
    }

    /// Not while it draws already: then it draws once more afterwards.
    func renderIfNeeded() { if isWaiting, !isRendering { render() } }

    func render() {
        guard !isOver else { return }
        (isWaiting, isRendering) = (false, true)
        defer { isRendering = false }
        let element = withObservationTracking(content) { [weak self] in
            // The new value is there only after this call.
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self?.renderIfNeeded() } }
            MainActor.assumeIsolated { self?.isWaiting = true }
        }
        root.set([element])
        root.box = Box(width: width)
        let size = root.size(in: width)
        setFrameSize(size)
        root.frame = bounds
        root.arrange()
        needsDisplay = true
        onResize(size)
    }

    func end() {
        isOver = true
        root.set([])
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        if let fill { fill.setFill(); path.fill() }
        if let edge {
            edge.setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius).stroke()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if let onClick { onClick() } else { super.mouseDown(with: event) } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); redraw() }
    /// The colours of the controls depend on the window.
    func redraw() { root.arrange(); needsDisplay = true }
}

// MARK: Text and pictures

/// `lines`: 0 for any number. `keeps`: never gets less space than it needs.
func text(_ string: String, _ face: Face = .callout, _ color: NSColor = Ink.text, lines: Int = 0, middle: Bool = false, width: CGFloat? = nil, trailing: Bool = false, keeps: Bool = false) -> Element {
    Element(Label.self) { $0.set(string, Label.Look(face: face, color: color, lines: lines, middle: middle, width: width, trailing: trailing, keeps: keeps)) }
}

/// The percentage of a usage alarm is always in view: if there is little space, the name is cut off instead, and the percentage gets its own line.
func title(_ alarm: PlannedAlarm, _ face: Face, lines: Int) -> Element {
    guard let parts = alarm.usageParts else { return text(alarm.title, face, lines: lines) }
    return Element(Label.self) {
        $0.set(alarm.title, Label.Look(face: face, color: Ink.text, lines: 1))
        $0.halves = (parts.name, parts.usage)
    }
}

final class Label: Part {
    struct Look: Equatable {
        var face = Face.body
        var color = Ink.text
        var lines = 0
        var middle = false
        var width: CGFloat?
        var trailing = false
        var keeps = false
    }
    private(set) var string = ""
    private var look = Look()
    /// Two lines instead of one that is too long.
    var halves: (String, String)?
    private var measured: [CGFloat: NSSize] = [:]

    func set(_ string: String, _ look: Look) {
        halves = nil
        guard string != self.string || look != self.look else { return }
        (self.string, self.look, measured) = (string, look, [:])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(string)
    }

    override var shrinks: Bool { !look.keeps && look.width == nil }

    private func styled(_ string: String, wraps: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        (style.minimumLineHeight, style.maximumLineHeight) = (look.face.line, look.face.line)
        let font = look.face.font, raise = (look.face.line - font.capHeight) / 2 - (-font.descender).rounded(.up)
        style.alignment = look.trailing ? .right : .left
        style.lineBreakMode = wraps ? .byWordWrapping : look.middle ? .byTruncatingMiddle : .byTruncatingTail
        return NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: look.color, .paragraphStyle: style, .baselineOffset: raise])
    }

    private func measure(_ string: String, _ width: CGFloat, lines: Int) -> NSSize {
        let natural = styled(string, wraps: false).size().width.rounded(.up)
        if lines == 1 || natural <= width && !string.contains("\n") { return NSSize(width: min(natural, width), height: look.face.line) }
        let box = styled(string, wraps: true).boundingRect(with: NSSize(width: width.isFinite ? width : 100_000, height: 100_000), options: .usesLineFragmentOrigin)
        let count = max((box.height / look.face.line).rounded(), 1)
        return NSSize(width: min(box.width.rounded(.up), width), height: (lines == 0 ? count : min(count, CGFloat(lines))) * look.face.line)
    }

    private func fits(_ width: CGFloat) -> Bool { halves == nil || measure(string, .infinity, lines: 1).width <= width }

    override func size(in width: CGFloat) -> NSSize {
        if let size = measured[width] { return size }
        var size = measure(string, look.width ?? width, lines: look.lines)
        if let halves, !fits(width) {
            let parts = [measure(halves.0, width, lines: 1), measure(halves.1, width, lines: 0)]
            size = NSSize(width: max(parts[0].width, parts[1].width), height: parts[0].height + parts[1].height)
        }
        if let fixed = look.width { size.width = fixed }
        if measured.count > 8 { measured = [:] }
        measured[width] = size
        return size
    }

    override func draw(_ dirtyRect: NSRect) {
        func draw(_ string: String, _ rect: NSRect, lines: Int) {
            styled(string, wraps: lines != 1).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        if let halves, !fits(bounds.width) {
            let line = look.face.line
            draw(halves.0, NSRect(x: 0, y: 0, width: bounds.width, height: line), lines: 1)
            draw(halves.1, NSRect(x: 0, y: line, width: bounds.width, height: bounds.height - line), lines: 0)
        } else {
            draw(string, bounds, lines: look.lines)
        }
    }
}

/// A symbol of macOS in one colour.
struct Sign {
    var name: String
    var face: Face
    var color: NSColor
    private var image: NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: face.size, weight: face.weight))
    }
    var size: NSSize { image?.size ?? .zero }

    func draw(in rect: NSRect, turned: Bool = false) {
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let size = image.size, box = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        context.saveGState()
        if turned {
            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: .pi / 2)
            context.translateBy(x: -rect.midX, y: -rect.midY)
        }
        context.beginTransparencyLayer(in: box.insetBy(dx: -4, dy: -4), auxiliaryInfo: nil)
        image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        color.setFill()
        box.insetBy(dx: -4, dy: -4).fill(using: .sourceIn)
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

/// Only a picture for the eye, if it does not say something.
func symbol(_ name: String, _ face: Face = .body, _ color: NSColor = Ink.text, width: CGFloat? = nil, turned: Bool = false) -> Element {
    Element(Picture.self) { ($0.sign, $0.width, $0.turned) = (Sign(name: name, face: face, color: color), width, turned) }
}

final class Picture: Part {
    var sign = Sign(name: "circle", face: .body, color: Ink.text)
    var width: CGFloat?
    var turned = false
    override func size(in width: CGFloat) -> NSSize {
        let size = sign.size
        return NSSize(width: self.width ?? size.width, height: size.height)
    }
    override func draw(_ dirtyRect: NSRect) { sign.draw(in: bounds, turned: turned) }
}

/// The round mark of a provider.
func dot(_ color: NSColor) -> Element { Element(Shape.self) { ($0.width, $0.height, $0.color, $0.used) = (9, 9, color, nil) } }
func line() -> Element { Element(Shape.self) { ($0.width, $0.height, $0.color, $0.used) = (nil, 1, Ink.line, nil) } }
/// How much is used, from 0 to 100.
func bar(_ used: Double) -> Element {
    Element(Shape.self) { ($0.width, $0.height, $0.color, $0.used) = (nil, 20, used < 70 ? nil : used < 90 ? Ink.orange : Ink.red, used) }
}

final class Shape: Part {
    fileprivate var width: CGFloat?
    fileprivate var height: CGFloat = 0
    /// Nil for the accent colour.
    fileprivate var color: NSColor?
    fileprivate var used: Double?
    override var fills: Bool { width == nil }
    override func size(in width: CGFloat) -> NSSize { NSSize(width: self.width ?? (width.isFinite ? width : 20), height: height) }
    override func draw(_ dirtyRect: NSRect) {
        guard let used else {
            color?.setFill()
            return NSBezierPath(roundedRect: bounds, xRadius: width == nil ? 0 : 4.5, yRadius: width == nil ? 0 : 4.5).fill()
        }
        let track = NSRect(x: 0, y: bounds.midY - 4, width: bounds.width, height: 8)
        Ink.bar.setFill()
        NSBezierPath(roundedRect: track, xRadius: 4, yRadius: 4).fill()
        (isActive ? color ?? Ink.accent : Ink.full).setFill()
        let part = min(max(used / 100, 0), 1) * track.width
        if part > 0 { NSBezierPath(roundedRect: NSRect(x: 0, y: track.minY, width: max(part, 8), height: 8), xRadius: 4, yRadius: 4).fill() }
    }
}
