import Foundation

/// When to ask the provider's tool again for one login folder.
struct ToolSchedule {
    /// The start of the last reading, also if it still runs.
    private(set) var started: Date?
    private var ended: Date?
    private var isAsking = false
    /// In a row. The first good answer sets it back.
    private var failures = 0

    /// `soon` is for the moment the user looks at the numbers, or the Mac wakes. There are never two readings at the same time.
    func isDue(_ now: Date, soon: Bool = false) -> Bool {
        guard !isAsking else { return false }
        guard let started else { return true }
        if soon, failures == 0 { return now.timeIntervalSince(ended ?? started) >= 10 }
        return now.timeIntervalSince(started) >= (soon ? 60 : pause)
    }

    private var pause: TimeInterval { [60, 60, 120, 300, 600][min(failures, 4)] }

    /// The next time to ask. Nil while a reading runs, because its end counts then.
    var next: Date? { isAsking ? nil : started.map { $0 + pause } }

    mutating func begin(_ now: Date) { (started, isAsking) = (now, true) }

    /// False if the user has cleared the numbers since `begun`. The answer can be from the old login then.
    mutating func end(_ begun: Date, now: Date, failed: Bool) -> Bool {
        isAsking = false
        guard started == begun else { return false }
        (ended, failures) = (now, failed ? failures + 1 : 0)
        return true
    }

    /// Asks again at once, but only after a reading that still runs.
    mutating func startAgain() { (started, ended, failures) = (nil, nil, 0) }

    /// One failure often passes by itself, and the last numbers are still good. Without numbers, the user has to know at once.
    func showsProblem(hasNumbers: Bool) -> Bool { failures > 1 || !hasNumbers }
}
