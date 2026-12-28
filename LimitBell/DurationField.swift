import SwiftUI

/// Number fields for a duration: days, hours and minutes for a week, hours and minutes for five hours.
/// Each number can be typed, or changed with the small buttons or the up and down arrow keys.
struct DurationField: View {
    let kind: LimitKind
    @Binding var minutes: Int

    var body: some View {
        let parts = DurationParts(minutes: minutes)
        HStack(spacing: 5) {
            if kind == .weekly {
                NumberField(name: "Days", unit: "d", top: 7, value: parts.days, step: { step($0 * 1440) }) {
                    set(DurationParts(days: $0, hours: parts.hours, minutes: parts.minutes))
                }
            }
            NumberField(name: "Hours", unit: "h", top: kind == .weekly ? 23 : 5, value: parts.hours, step: { step($0 * 60) }) {
                set(DurationParts(days: parts.days, hours: $0, minutes: parts.minutes))
            }
            NumberField(name: "Minutes", unit: "min", top: 59, value: parts.minutes, step: { step($0) }) {
                set(DurationParts(days: parts.days, hours: parts.hours, minutes: $0))
            }
        }
    }

    private func set(_ parts: DurationParts) { minutes = parts.total(limitedTo: kind) }
    private func step(_ change: Int) { minutes = DurationParts.stepped(minutes, by: change, limitedTo: kind) }
}

struct NumberField: View {
    let name: String
    let unit: String
    let top: Int
    var width: CGFloat = 32
    let value: Int
    /// Called with 1 or -1.
    let step: (Int) -> Void
    let set: (Int) -> Void
    /// For a number that counts only when it is complete: called when the user presses Return or leaves the field.
    var finish: (() -> Void)?
    /// Turns true to put the cursor into this field.
    var takesFocus = false
    /// What is in the field. It can be empty for a moment while the user types.
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField(name, text: Binding { text } set: { typed($0) })
                .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit()
                .frame(width: width)
                .focused($isFocused)
                .accessibilityLabel(name)
                .onKeyPress(.upArrow) { step(1); return .handled }
                .onKeyPress(.downArrow) { step(-1); return .handled }
                // Return and Enter. Handled here, so that the key does not also stop an alarm that rings.
                .onKeyPress(keys: [.return, KeyEquivalent("\u{3}")]) { _ in
                    guard finish != nil else { return .ignored }
                    isFocused = false
                    return .handled
                }
            Stepper(name) { step(1) } onDecrement: { step(-1) }
                .labelsHidden()
            Text(unit).foregroundStyle(.secondary).fixedSize()
        }
        .onAppear { text = String(value) }
        .onChange(of: value) { if (Int(text) ?? 0) != value { text = String(value) } }
        .onChange(of: isFocused) {
            if isFocused {
                // Typing then replaces the number instead of adding to it.
                DispatchQueue.main.async { (NSApp.keyWindow?.firstResponder as? NSText)?.selectAll(nil) }
            } else {
                text = String(value)
                finish?()
            }
        }
        .onChange(of: takesFocus, initial: true) { if takesFocus { isFocused = true } }
    }

    /// Only typing comes here. A value that changes from outside must never be written back.
    private func typed(_ new: String) {
        guard new != text else { return }
        let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(4))
        let number = min(Int(digits) ?? 0, top)
        text = digits.isEmpty ? "" : String(number)
        if number != value { set(number) }
    }
}
