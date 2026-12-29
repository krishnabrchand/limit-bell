import Foundation
import Observation

/// The percentages at which an alarm rings. One line while there are none, and three in a row otherwise.
@Observable final class UsageLevelsEditor {
    private let kind: LimitKind
    @ObservationIgnored private let load: () -> UsageLevels
    @ObservationIgnored private let save: (UsageLevels) -> Void
    @ObservationIgnored private let onAdd: () -> Void
    /// The number that the user is typing, and the level that it will replace. Until it is complete, it does not count.
    private var typed: (level: Int, number: Int)?
    /// The level that was just added, until the cursor has left its field.
    @ObservationIgnored private var added: Int?
    /// A level keeps its field when it gets another number, also if the order changes. So the cursor stays in the field that the user clicked.
    @ObservationIgnored private var fields: [Int: AnyHashable] = [:]

    init(kind: LimitKind, load: @escaping () -> UsageLevels, save: @escaping (UsageLevels) -> Void, onAdd: @escaping () -> Void) {
        (self.kind, self.load, self.save, self.onAdd) = (kind, load, save, onAdd)
    }

    /// `reached`: the highest number of this period. `spent`: the levels that ring no more in this period.
    func content(_ levels: UsageLevels, used: Int, reached: Int, spent: [Int]) -> Element {
        let numbers = levels.percentages, waiting = spent.filter { $0 != typed?.level }
        return column(6, Box(fills: true)) {
            row {
                text("Usage alarms")
                space()
                button("Add", .link, enabled: numbers.count < UsageLevels.most) { [self] in add(above: max(used, reached)) }.says("Add \(kind.title) usage alarm")
            }
            if !numbers.isEmpty { grid(numbers.map(field)) }
            if !waiting.isEmpty {
                let list = waiting.map { "\($0)%" }.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
                text(waiting.count == 1 ? "\(list) is already reached. It rings in the next period." : "\(list) are already reached. They ring in the next period.", .caption, Ink.secondary)
            }
        }
    }

    private func field(_ level: Int) -> Element {
        row(3) {
            row(2) {
                numberField("\(kind.title) usage alarm", "%", UsageLevels.range.upperBound, typed?.level == level ? typed!.number : level, small: true, takesFocus: added == level,
                            step: { [self] in step(level, by: $0) }, finish: { [self] in finish() }) { [self] in typed = (level, $0) }
            }
            button(symbol: "xmark.circle.fill", face: .callout) { [self] in remove(level) }.says("Remove \(level)%").help("Remove \(level)%")
        }.id(fields[level] ?? AnyHashable(level))
    }

    /// Takes over what the user has typed, and then makes the change to `level`, which can have a new number by then.
    /// A typed number that is not possible, or already there, gives way to the old one.
    func finish(_ level: Int = 0, then change: (inout UsageLevels, Int) -> Void = { _, _ in }) {
        let old = load()
        var new = old, level = level
        if let typed, new.replacing(typed.level, with: typed.number) != new {
            replace(typed.level, with: typed.number, in: &new)
            if typed.level == level { level = typed.number }
        }
        if typed != nil { typed = nil }
        added = nil
        change(&new, level)
        if new != old { save(new) }
    }

    private func replace(_ level: Int, with number: Int, in levels: inout UsageLevels) {
        let new = levels.replacing(level, with: number)
        guard new != levels else { return }
        (fields[number], fields[level]) = (fields[level] ?? AnyHashable(level), AnyHashable(UUID()))
        levels = new
    }

    private func step(_ level: Int, by change: Int) { finish(level) { replace($1, with: $1 + change, in: &$0) } }

    private func remove(_ level: Int) { finish(level) { levels, level in levels = UsageLevels(levels.percentages.filter { $0 != level }) } }

    private func add(above highest: Int) {
        var suggestion: Int?
        finish { levels, _ in
            suggestion = levels.suggestion(above: highest)
            // The cursor goes to the new field as soon as it is there.
            added = suggestion
            levels = UsageLevels(levels.percentages + [suggestion].compactMap(\.self))
        }
        if suggestion != nil { onAdd() }
    }
}
