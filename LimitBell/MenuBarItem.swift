import AppKit
import Observation

/// The item in the menu bar, and the panel below it. The panel exists only while it is open.
final class MenuBarItem: NSObject, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: AppStore, view: PanelView
    private(set) var panel: Panel?
    private var timer: Timer?
    private var shown: (symbol: String, text: String?) = ("", nil)
    /// A click on the item closes the panel first. The same click must not open it again.
    private var closed = Date.distantPast

    init(_ store: AppStore, showSettings: @escaping () -> Void) {
        (self.store, view) = (store, PanelView(store))
        super.init()
        view.showSettings = { [weak self] in
            self?.close()
            showSettings()
        }
        if #available(macOS 27, *) {
            item.expandedInterfaceDelegate = self
        } else if let button = item.button {
            (button.target, button.action) = (self, #selector(clicked))
            button.sendAction(on: .leftMouseDown)
        }
        update()
    }

    /// Symbol and text are one picture, because a title in the menu bar needs more memory.
    private func update() {
        let new = withObservationTracking { () -> (String, String?) in
            if let title = store.ringingTitle { return ("bell.and.waves.left.and.right.fill", title) }
            return ("bell.badge", store.menuBarText)
        } onChange: { [weak self] in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self?.update() } }
        }
        guard new != shown, let button = item.button else { return }
        shown = new
        button.image = Self.picture(new.0, new.1)
        button.setAccessibilityLabel(["LimitBell", new.1].compactMap(\.self).joined(separator: ", "))
    }

    static func picture(_ symbol: String, _ text: String?) -> NSImage {
        let sign = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) ?? NSImage()
        let title = NSAttributedString(string: text ?? "", attributes: [.font: Face.body.font, .foregroundColor: NSColor.black])
        let start = sign.size.width + (text == nil ? 0 : 5)
        let size = NSSize(width: (start + (text == nil ? 0 : title.size().width)).rounded(.up), height: max(sign.size.height.rounded(.up), 18))
        let image = NSImage(size: size)
        // In color, although only the shape counts: macOS does not draw symbols into a gray picture.
        // One for each kind of screen. macOS keeps many copies of a picture that it has to draw itself.
        for scale in [1, 2] {
            guard let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            pixels.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
            sign.draw(in: NSRect(x: 0, y: (size.height - sign.size.height) / 2, width: sign.size.width, height: sign.size.height))
            title.draw(at: NSPoint(x: start, y: ((size.height - title.size().height) / 2).rounded()))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(pixels)
        }
        image.isTemplate = true
        return image
    }

    // MARK: Panel

    @objc private func clicked() { if panel == nil, canOpen { open() } else { close() } }
    private var canOpen: Bool { closed.timeIntervalSinceNow < -0.2 }

    func open() {
        guard panel == nil, let place = item.button?.window else { return }
        let panel = Panel(view), area = (place.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        view.open()
        panel.delegate = self
        panel.onClose = { [weak self] in self?.close() }
        panel.topLeft = NSPoint(x: max(min(place.frame.minX, area.maxX - Panel.width - 8), area.minX), y: place.frame.minY - 2)
        panel.host.render()
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        // The shadow gets the round corners only after macOS has drawn them.
        DispatchQueue.main.async { panel.invalidateShadow() }
        // No field has the cursor until the user clicks.
        panel.makeFirstResponder(nil)
        if #unavailable(macOS 27) { DispatchQueue.main.async { [self] in if self.panel != nil { item.button?.highlight(true) } } }
        let timer = Timer(timeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { [weak self] in self?.view.tick() } }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        closed = .now
        timer?.invalidate()
        // A number that is being typed counts.
        panel.makeFirstResponder(nil)
        view.finish()
        panel.delegate = nil
        panel.host.end()
        panel.close()
        if #available(macOS 27, *) { item.expandedInterfaceSession?.cancel() } else { item.button?.highlight(false) }
    }

    func windowDidResignKey(_ notification: Notification) { close() }
    func windowDidBecomeKey(_ notification: Notification) { panel?.host.redraw() }
}

@available(macOS 27, *) extension MenuBarItem: NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        if canOpen { open() } else { DispatchQueue.main.async { expandedInterfaceSession.cancel() } }
    }
    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) { close() }
}

/// Floats below the menu bar. It takes the keyboard, but the app that the user works in stays the active one.
class Panel: NSPanel {
    static let width: CGFloat = 340
    private let view: PanelView
    let host: Host
    var topLeft = NSPoint.zero
    var onClose: () -> Void = {}

    required init(_ view: PanelView) {
        self.view = view
        host = Host(width: Self.width) { view.content }
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 100), styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        (isReleasedWhenClosed, isOpaque, backgroundColor, hasShadow) = (false, false, .clear, true)
        (level, colorSpace, animationBehavior) = (.popUpMenu, .sRGB, .none)
        (hidesOnDeactivate, autorecalculatesKeyViewLoop) = (false, true)
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        title = "LimitBell"
        if #available(macOS 26, *) {
            let back = NSGlassEffectView()
            back.cornerRadius = Self.radius
            back.contentView = host
            // The glass has a shadow of its own. Only the part inside the round corners may stay, because macOS makes the shadow of the window from what it sees.
            let clip = NSView()
            clip.wantsLayer = true
            clip.layer?.cornerRadius = Self.radius
            clip.layer?.cornerCurve = .continuous
            clip.layer?.masksToBounds = true
            clip.addSubview(back)
            back.autoresizingMask = [.width, .height]
            contentView = clip
            back.frame = clip.bounds
        } else {
            let back = NSVisualEffectView()
            (back.material, back.state, back.maskImage) = (.menu, .active, Self.mask)
            back.addSubview(host)
            contentView = back
            (host.edge, host.radius) = (Ink.windowEdge, Self.radius)
        }
        host.onResize = { [weak self] size in
            guard let self else { return }
            // The upper edge stays at the menu bar.
            let frame = NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
            if frame != self.frame { setFrame(frame, display: false) }
        }
    }

    private static let radius: CGFloat = 16
    /// In the colour space of the window. Otherwise macOS loads tables to convert it.
    private static let mask: NSImage = {
        let size = 2 * radius + 1, image = NSImage(size: NSSize(width: size, height: size))
        if let context = CGContext(data: nil, width: Int(size) * 2, height: Int(size) * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            context.scaleBy(x: 2, y: 2)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: size, height: size), cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            if let picture = context.makeImage() {
                let pixels = NSBitmapImageRep(cgImage: picture)
                pixels.size = image.size
                image.addRepresentation(pixels)
            }
        }
        (image.capInsets, image.resizingMode) = (NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius), .stretch)
        return image
    }()

    override var canBecomeKey: Bool { true }

    /// Comes here only if no field uses the key.
    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}": host.act { view.pressReturn() }
        case "\t": selectNextKeyView(nil)
        case "\u{19}": selectPreviousKeyView(nil)
        case "\u{1B}": onClose()
        default: super.keyDown(with: event)
        }
    }
    override func cancelOperation(_ sender: Any?) { onClose() }

    /// LimitBell has no menu for these, because a menu needs memory.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown, event.modifierFlags.contains(.command) else { return false }
        let isShifted = event.modifierFlags.contains(.shift)
        switch event.characters(byApplyingModifiers: .command)?.lowercased() {
        case "x": return NSApp.sendAction(#selector(NSText.cut), to: nil, from: self)
        case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "v": return NSApp.sendAction(#selector(NSText.paste), to: nil, from: self)
        case "a": return NSApp.sendAction(#selector(NSText.selectAll), to: nil, from: self)
        case "z":
            guard let undo = (firstResponder as? NSTextView)?.undoManager else { return false }
            if isShifted { undo.redo() } else { undo.undo() }
        case ",": view.showSettings()
        case "w": onClose()
        case "q": NSApp.terminate(nil)
        default: return false
        }
        return true
    }
}
