import SwiftUI

/// A small window above all other windows. Replaces the notification when macOS does not permit one.
/// Shows one alarm at a time, and how many more are waiting.
final class AlarmWindow {
    private var panel: NSPanel?
    private var shown: (id: String, since: Date)?
    var contentView: NSView? { panel?.contentView }

    /// Opens the window, or changes what it shows.
    func show(_ alarm: PlannedAlarm, waiting: Int, snoozeMinutes: Int, onStop: @escaping () -> Void, onSnooze: @escaping () -> Void) {
        if shown?.id != alarm.id { shown = (alarm.id, .now) }
        // The second click of a double-click must not answer the next alarm, which has just appeared in the same place.
        func answer(_ action: @escaping () -> Void) -> () -> Void {
            { [weak self] in if let shown = self?.shown, Date().timeIntervalSince(shown.since) > 0.5 { action() } }
        }
        let view = AlarmWindowView(alarm: alarm, waiting: waiting, snoozeMinutes: snoozeMinutes, onStop: answer(onStop), onSnooze: answer(onSnooze))
        if let panel, let host = panel.contentView as? NSHostingView<AlarmWindowView> {
            // The upper right corner stays where it is, also if the user has moved the window.
            host.rootView = view
            let size = host.fittingSize, old = panel.frame
            let bottom = max(old.maxY - size.height, panel.screen?.visibleFrame.minY ?? -.infinity)
            panel.setFrame(NSRect(x: old.maxX - size.width, y: bottom, width: size.width, height: size.height), display: true)
            return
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
    }

    func close() {
        panel?.close()
        panel = nil
        shown = nil
    }
}

struct AlarmWindowView: View {
    let alarm: PlannedAlarm
    let waiting: Int
    let snoozeMinutes: Int
    let onStop: () -> Void
    let onSnooze: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.and.waves.left.and.right.fill").font(.title2).foregroundStyle(.orange)
            // A long description scrolls, so that the window stays small and the buttons stay in view.
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 2) { title; message; more }
                VStack(alignment: .leading, spacing: 2) { title; ScrollView { message }.scrollIndicatorsFlash(onAppear: true); more }
            }
            .id(alarm.id)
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

    @ViewBuilder private var more: some View {
        if waiting > 0 { Text(Format.waiting(waiting)).font(.caption.weight(.semibold)).foregroundStyle(.orange).padding(.top, 3) }
    }

    private var message: some View {
        Text(alarm.body).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
