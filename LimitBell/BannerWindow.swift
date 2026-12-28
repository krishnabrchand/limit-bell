import SwiftUI

/// A silent message at the top right that goes away by itself, like a banner of macOS. Replaces it when macOS does not permit one.
/// It never takes the keyboard from the app that the user works in.
final class BannerWindow {
    static let length: TimeInterval = 6
    private(set) var panel: NSPanel?
    private var current: PlannedAlarm?
    /// Another kind of message waits until this one is gone.
    private var next: [PlannedAlarm] = []
    private var end = Date.distantPast
    private var timer: Timer?
    /// Where the alarm window is. The banner goes below it.
    var alarmFrame: () -> NSRect? = { nil }
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    /// The user can still see this kind of message, or will see it next.
    func contains(_ id: String) -> Bool { ([current].compactMap(\.self) + next).contains { $0.baseID == id } }

    func show(_ message: PlannedAlarm) {
        // "All done" says more than a message about single tasks.
        func isReplaced(_ old: PlannedAlarm) -> Bool {
            old.baseID == message.baseID || message.baseID == PlannedAlarm.allTasksID && old.baseID == PlannedAlarm.eachTaskID
        }
        next.removeAll(where: isReplaced)
        if let current, !isReplaced(current) { next.append(message) } else { open(message) }
    }

    /// An alarm says it now.
    func drop(_ id: String) {
        next.removeAll { $0.baseID == id }
        if current?.baseID == id { close() }
    }

    func close() {
        timer?.invalidate()
        panel?.close()
        (timer, panel, current) = (nil, nil, nil)
        if !next.isEmpty { open(next.removeFirst()) }
    }

    private func open(_ message: PlannedAlarm) {
        let host = BannerHost(rootView: BannerView(message: message))
        host.onClick = { [weak self] in self?.close() }
        let panel = self.panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.maxY - panel.frame.height - 16))
        }
        (self.panel, current, end) = (panel, message, .now + Self.length)
        stayBelowAlarm()
        panel.orderFrontRegardless()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { [weak self] in self?.check() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        guard let panel else { return }
        stayBelowAlarm()
        // Stays while the pointer is on it, and a moment longer.
        if panel.frame.contains(pointer()) { end = max(end, .now + 1) }
        if end <= .now { close() }
    }

    private func stayBelowAlarm() {
        guard let panel, let alarm = alarmFrame(), alarm.intersects(panel.frame) else { return }
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: alarm.minY - panel.frame.height - 10))
    }
}

private final class BannerHost: NSHostingView<BannerView> {
    var onClick: () -> Void = {}
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct BannerView: View {
    let message: PlannedAlarm

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.fill").font(.title2).foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(message.title).font(.headline).lineLimit(2)
                Text(message.body).font(.callout).foregroundStyle(.secondary).lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 340)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.separator) }
    }
}
