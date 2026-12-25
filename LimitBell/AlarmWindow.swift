import SwiftUI

/// A small window above all other windows. Replaces the notification when macOS does not permit one.
final class AlarmWindow {
    private var panel: NSPanel?
    var contentView: NSView? { panel?.contentView }

    func show(_ alarm: PlannedAlarm, snoozeMinutes: Int, onStop: @escaping () -> Void, onSnooze: @escaping () -> Void) {
        close()
        let host = NSHostingView(rootView: AlarmWindowView(alarm: alarm, snoozeMinutes: snoozeMinutes, onStop: onStop, onSnooze: onSnooze))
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
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

struct AlarmWindowView: View {
    let alarm: PlannedAlarm
    let snoozeMinutes: Int
    let onStop: () -> Void
    let onSnooze: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.and.waves.left.and.right.fill").font(.title2).foregroundStyle(.orange)
            // A long description scrolls, so that the window stays small and the buttons stay in view.
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 2) { title; message }
                VStack(alignment: .leading, spacing: 2) { title; ScrollView { message }.scrollIndicatorsFlash(onAppear: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: 156, alignment: .leading)
            VStack(spacing: 6) {
                Button(action: onStop) { Text("Stop").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button(action: onSnooze) { Text("Snooze \(Format.duration(minutes: snoozeMinutes))").frame(maxWidth: .infinity) }
            }
            .fixedSize()
        }
        .padding(14)
        .frame(width: 380)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 14))
    }

    private var title: some View { Text(alarm.title).font(.headline).lineLimit(2) }

    private var message: some View {
        Text(alarm.body).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
