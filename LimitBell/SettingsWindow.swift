import AppKit
import Observation

/// Opens the settings window. It is a program of its own, so its memory is free again as soon as the user closes it.
/// If one of the two programs ends, the other one notices it at the end of the pipe.
final class SettingsWindow {
    private let store: AppStore
    private(set) var process: Process?
    private var line: MessageLine?
    /// How often the user has asked for the window, so that an open one comes to the front.
    private var openings = 0
    /// The number of the last change that came from the window.
    private var answered = 0
    private var isWaiting = false

    init(_ store: AppStore) { self.store = store }

    func open(arguments: [String] = []) {
        openings += 1
        guard line == nil else { return send() }
        // `Process` ends LimitBell if it gets no program at all.
        guard let program = Bundle.main.url(forAuxiliaryExecutable: "LimitBellSettings") else { return NSSound.beep() }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = program
        process.arguments = arguments
        (process.standardInput, process.standardOutput) = (input, output)
        do { try process.run() } catch { return NSSound.beep() }
        (self.process, answered) = (process, 0)
        line = MessageLine(input: output.fileHandleForReading, output: input.fileHandleForWriting) { [weak self] message in
            guard let self, let change = try? JSONDecoder().decode(SettingsChange.self, from: message) else { return }
            store.take(change)
            answered = change.number
            send()
        } onEnd: { [weak self] in
            guard let self else { return }
            line?.close()
            (line, self.process) = (nil, nil)
        }
        send()
    }

    /// The window always gets the whole state. It is small, and nothing can be forgotten.
    private func send() {
        guard let line else { return }
        isWaiting = false
        var state = withObservationTracking { store.settingsState } onChange: { [weak self] in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { if let self, self.isWaiting { self.send() } } }
            MainActor.assumeIsolated { self?.isWaiting = true }
        }
        (state.openings, state.answered) = (openings, answered)
        line.send(state)
    }
}
