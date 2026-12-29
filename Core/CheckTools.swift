#if DEBUG
import AppKit

/// What the checks of both programs need. They send events only to their own windows off screen, so nothing reaches other apps.
enum CheckTools {
    final class Window: NSWindow {
        // The controls behave as in the focused window, without taking the real focus.
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    static func open(_ view: NSView, _ size: NSSize) -> Window {
        let window = Window(contentRect: NSRect(origin: .init(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        return window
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

    /// Two pixels per point on every screen, so that the text is sharp.
    static func save(_ view: NSView, _ url: URL) {
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
