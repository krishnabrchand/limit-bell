import AppKit

/// A small window above all other windows. Replaces the notification when macOS does not permit one.
/// Shows one alarm at a time, and how many more are waiting.
final class AlarmWindow {
    private var panel: FloatingPanel?
    var contentView: Host? { panel?.host }
    var frame: NSRect? { panel?.frame }

    /// Opens the window, or changes what it shows. Returns true if the buttons are now in another place on the screen.
    func show(_ alarm: PlannedAlarm, waiting: Int, snoozeMinutes: Int, onStop: @escaping () -> Void, onSnooze: @escaping () -> Void) -> Bool {
        let content = Self.content(alarm, waiting: waiting, snoozeMinutes: snoozeMinutes, onStop: onStop, onSnooze: onSnooze)
        if let panel {
            // The upper right corner stays where it is, also if the user has moved the window.
            let old = panel.frame
            panel.host.content = { content }
            panel.host.render()
            let size = panel.host.frame.size
            let bottom = max(old.maxY - size.height, panel.screen?.visibleFrame.minY ?? -.infinity)
            panel.setFrame(NSRect(x: old.maxX - size.width, y: bottom, width: size.width, height: size.height), display: true)
            return panel.frame.maxY != old.maxY
        }
        let panel = FloatingPanel(width: 380, radius: 14) { content }
        panel.isMovableByWindowBackground = true
        panel.title = "LimitBell"
        panel.show()
        panel.orderFrontRegardless()
        self.panel = panel
        return true
    }

    func close() {
        panel?.host.end()
        panel?.close()
        panel = nil
    }

    static func content(_ alarm: PlannedAlarm, waiting: Int, snoozeMinutes: Int, onStop: @escaping () -> Void, onSnooze: @escaping () -> Void) -> Element {
        let icon = "bell.and.waves.left.and.right.fill"
        return column(6, Box(padding: 14, fills: true)) {
            row(12) {
                symbol(icon, .title2, Ink.orange)
                column(2, Box(fills: true)) {
                    title(alarm, .headline, lines: 2)
                    // A long description scrolls, so that the window stays small and the buttons stay in view.
                    scroll({ 156 - $0 }, flashes: true, text(alarm.body, .callout, Ink.secondary)).id(alarm.id)
                }
                column(6, Box(hugs: true)) {
                    button("Stop", .prominent, wide: true, onStop)
                    button("Snooze \(Format.duration(minutes: snoozeMinutes))", wide: true, onSnooze)
                }
            }
            // Below the buttons, because they must not move when another alarm starts to ring while the user clicks.
            if waiting > 0 {
                row(12) {
                    space(Sign(name: icon, face: .title2, color: Ink.orange).size.width, grows: false)
                    text(Format.waiting(waiting), .caption.weight(.semibold), Ink.orange)
                }
            }
        }
    }
}

/// For the alarm and the banner: at the top right, above all other windows, and never with the keyboard.
final class FloatingPanel: NSPanel {
    let host: Host

    init(width: CGFloat, radius: CGFloat, content: @escaping () -> Element) {
        host = Host(width: width, content: content)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        (isReleasedWhenClosed, isOpaque, backgroundColor, hasShadow) = (false, false, .clear, true)
        (level, colorSpace, hidesOnDeactivate, animationBehavior) = (.statusBar, .sRGB, false, .none)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        (host.fill, host.radius) = (Ink.window, radius)
        contentView = host
    }

    func show() {
        host.render()
        let size = host.frame.size
        setContentSize(size)
        if let area = NSScreen.main?.visibleFrame { setFrameOrigin(NSPoint(x: area.maxX - size.width - 16, y: area.maxY - size.height - 16)) }
    }
}
