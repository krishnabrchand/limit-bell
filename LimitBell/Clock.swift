import AppKit

/// Waits for the next moment at which something can happen. LimitBell sleeps in between.
/// It follows the time of day, also when the Mac sleeps, or when the clock is set to another time.
final class Clock {
    private var timer: DispatchSourceTimer?
    /// macOS delays the timers of an app without a window, to save energy. An alarm must not wait.
    private var activity: NSObjectProtocol?

    func start(onTime: @escaping @MainActor @Sendable () -> Void, onWake: @escaping @MainActor @Sendable () -> Void) {
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Alarms")
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.setEventHandler { MainActor.assumeIsolated(onTime) }
        timer.activate()
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated(onWake) }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(onTime) }
        }
    }

    func wait(until date: Date) {
        timer?.schedule(wallDeadline: .now() + max(date.timeIntervalSinceNow, 0), leeway: .milliseconds(50))
    }
}

/// Tells when a file in one of the folders comes, goes or is replaced, and when one of the processes ends.
final class FileWatch {
    var onChange: () -> Void = {}
    private var folders: [URL: DispatchSourceFileSystemObject] = [:]
    private var processes: [Int32: DispatchSourceProcess] = [:]
    private var isWaiting = false

    /// A folder that is not there yet is tried again with the next call.
    func watch(_ wanted: [URL], processes ids: Set<Int32>) {
        for (folder, source) in folders where !wanted.contains(folder) {
            source.cancel()
            folders[folder] = nil
        }
        for folder in wanted where folders[folder] == nil {
            let file = open(folder.path, O_EVTONLY)
            guard file >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .delete, .rename], queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.folderChanged(folder) } }
            source.setCancelHandler { Darwin.close(file) }
            source.activate()
            folders[folder] = source
        }
        for (id, source) in processes where !ids.contains(id) {
            source.cancel()
            processes[id] = nil
        }
        for id in ids where processes[id] == nil && id > 1 {
            let source = DispatchSource.makeProcessSource(identifier: id, eventMask: .exit, queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
            source.activate()
            processes[id] = source
        }
    }

    private func folderChanged(_ folder: URL) {
        // The folder itself is gone. A new one can have the same name.
        if let source = folders[folder], !source.data.isDisjoint(with: [.delete, .rename]) {
            source.cancel()
            folders[folder] = nil
        }
        changed()
    }

    /// A script writes a file in several steps. They count as one.
    private func changed() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            isWaiting = false
            onChange()
        }
    }
}
