import SwiftUI

/// A small window above all other windows. Replaces the notification when macOS does not permit one.
/// Shows one alarm at a time, and how many more are waiting.
final class AlarmWindow {
    private var panel: NSPanel?
    var contentView: NSView? { panel?.contentView }
    var frame: NSRect? { panel?.frame }

    /// Opens the window, or changes what it shows. Returns true if the buttons are now in another place on the screen.
    func show(_ alarm: PlannedAlarm, waiting: Int, snoozeMinutes: Int, onStop: @escaping () -> Void, onSnooze: @escaping () -> Void) -> Bool {
        let view = AlarmWindowView(alarm: alarm, waiting: waiting, snoozeMinutes: snoozeMinutes, onStop: onStop, onSnooze: onSnooze)
        if let panel, let host = panel.contentView as? NSHostingView<AlarmWindowView> {
            // The upper right corner stays where it is, also if the user has moved the window.
            host.rootView = view
            let size = host.fittingSize, old = panel.frame
            let bottom = max(old.maxY - size.height, panel.screen?.visibleFrame.minY ?? -.infinity)
            panel.setFrame(NSRect(x: old.maxX - size.width, y: bottom, width: size.width, height: size.height), display: true)
            return panel.frame.maxY != old.maxY
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 16, y: area.maxY - size.height - 16))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        return true
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

/// The title of an alarm. The percentage of a usage alarm is always in view: if there is little space, the name is cut off instead.
struct AlarmTitle: View {
    let alarm: PlannedAlarm
    let lines: Int

    var body: some View {
        if let parts = alarm.usageParts {
            ViewThatFits(in: .horizontal) {
                Text(alarm.title).lineLimit(1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(parts.name).lineLimit(1)
                    Text(parts.usage).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(alarm.title)
        } else {
            Text(alarm.title).lineLimit(lines)
        }
    }
}

struct AlarmWindowView: View {
    let alarm: PlannedAlarm
    let waiting: Int
    let snoozeMinutes: Int
    let onStop: () -> Void
    let onSnooze: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                icon
                // A long description scrolls, so that the window stays small and the buttons stay in view.
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 2) { title; message }
                    VStack(alignment: .leading, spacing: 2) { title; ScrollView { message }.scrollIndicatorsFlash(onAppear: true) }
                }
                .id(alarm.id)
                .frame(maxWidth: .infinity, maxHeight: 156, alignment: .leading)
                VStack(spacing: 6) {
                    Button(action: onStop) { Text("Stop").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                    Button(action: onSnooze) { Text("Snooze \(Format.duration(minutes: snoozeMinutes))").frame(maxWidth: .infinity) }
                }
                .fixedSize()
            }
            // Below the buttons, because they must not move when another alarm starts to ring while the user clicks.
            if waiting > 0 {
                HStack(spacing: 12) {
                    icon.hidden().frame(height: 0)
                    Text(Format.waiting(waiting)).font(.caption.weight(.semibold)).foregroundStyle(.orange)
                }
            }
        }
        .padding(14)
        .frame(width: 380)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 14))
    }

    private var icon: some View {
        Image(systemName: "bell.and.waves.left.and.right.fill").font(.title2).foregroundStyle(.orange)
    }

    private var title: some View { AlarmTitle(alarm: alarm, lines: 2).font(.headline) }

    private var message: some View {
        Text(alarm.body).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
