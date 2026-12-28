import Foundation
import Testing

struct ToolScheduleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// Each reading starts when it is due, and its answer comes 2 seconds later. Returns the schedule and the start of the last one.
    private func after(_ failed: Bool...) -> (ToolSchedule, Date) {
        var schedule = ToolSchedule(), now = start
        for failed in failed {
            while !schedule.isDue(now) { now += 1 }
            schedule.begin(now)
            let counts = schedule.end(now, now: now + 2, failed: failed)
            #expect(counts)
        }
        return (schedule, now)
    }

    /// The seconds from the start of the last reading to the next one.
    private func wait(_ state: (ToolSchedule, Date), soon: Bool = false) -> Int? {
        (2...1000).first { state.0.isDue(state.1 + Double($0), soon: soon) }
    }

    @Test func readingsComeOnceAMinute() {
        #expect(ToolSchedule().isDue(start))
        #expect(wait(after(false)) == 60)
        #expect(wait(after(false, false)) == 60)
    }

    @Test func failuresWaitLongerEachTime() {
        #expect(wait(after(true)) == 60)
        #expect(wait(after(true, true)) == 120)
        #expect(wait(after(true, true, true)) == 300)
        #expect(wait(after(true, true, true, true)) == 600)
        #expect(wait(after(true, true, true, true, true)) == 600)
        // The first good answer brings back the minute, and the next failure starts from the beginning.
        #expect(wait(after(true, true, true, true, false)) == 60)
        #expect(wait(after(true, true, true, false, true, true)) == 120)
    }

    @Test func openingThePanelAsksSooner() {
        // 10 seconds after the answer, which came 2 seconds after the start.
        #expect(wait(after(false), soon: true) == 12)
        for state in [after(true), after(true, true), after(true, true, true, true)] { #expect(wait(state, soon: true) == 60) }
    }

    @Test func onlyOneReadingAtATime() {
        var schedule = ToolSchedule()
        schedule.begin(start)
        #expect(!schedule.isDue(start + 1000) && !schedule.isDue(start + 1000, soon: true))
        // The user clears the numbers. The old answer does not count, and the next reading starts only after it.
        schedule.startAgain()
        #expect(!schedule.isDue(start + 1, soon: true))
        let counts = schedule.end(start, now: start + 2, failed: true)
        #expect(!counts)
        #expect(schedule.isDue(start + 2) && schedule.showsProblem(hasNumbers: true) == false)
    }

    @Test func theMessageComesAfterTheSecondFailure() {
        #expect(!after(true).0.showsProblem(hasNumbers: true))
        #expect(after(true, true).0.showsProblem(hasNumbers: true))
        #expect(!after(true, false, true).0.showsProblem(hasNumbers: true))
        // An account that has never had numbers.
        #expect(after(true).0.showsProblem(hasNumbers: false))
    }
}
