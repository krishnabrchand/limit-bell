import Foundation

nonisolated struct ReadFailure: LocalizedError, Equatable {
    var errorDescription: String?
    /// The tool works, but nobody is signed in with this folder.
    var isSignedOut = false
    /// What to type in Terminal to sign in.
    var command: String?
}

/// Why a tool did not give the limits. A later case tells the user more: if the tool answers, it works.
nonisolated enum ToolFailure: Error, Equatable {
    case silent(seconds: Int)
    /// It ended, and these were its last words.
    case ended(String)
    case needsNode
    case tooOld
    /// A clear answer, to be read after the name of the tool.
    case said(String)
    case signedOut

    var isAnswer: Bool { rank > 3 }
    var isSilent: Bool { rank == 0 }
    var rank: Int {
        switch self {
        case .silent: 0
        case .ended: 1
        case .needsNode: 2
        case .tooOld: 3
        case .said: 4
        case .signedOut: 5
        }
    }
}

/// Runs a provider's own command-line tool and exchanges lines of JSON with it.
/// The tool uses its own login. LimitBell never sees or reads it.
nonisolated struct ToolProcess {
    private let process = Process()
    private let output = Pipe()
    private let writer: FileHandle
    private let errors: LastWords
    private let timeout: TimeInterval
    /// In the time that the Mac is awake.
    private let end: TimeInterval

    /// `environment` adds to the current one; nil removes a variable.
    init(tool: URL, arguments: [String], environment changes: [String: String?] = [:], directory: URL, timeout: TimeInterval, places: ToolPlaces) throws {
        let input = Pipe(), problems = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = places.path(for: tool)
        for (key, value) in changes { environment[key] = value }
        process.environment = environment
        process.currentDirectoryURL = directory
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, problems)
        writer = input.fileHandleForWriting
        // A tool that stops early must give an error, not end LimitBell.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        (self.timeout, end) = (timeout, ProcessInfo.processInfo.systemUptime + timeout)
        // Without this, macOS keeps each finished process until the thread that started it ends.
        process.terminationHandler = { _ in }
        do { try process.run() } catch {
            // A script whose first line names a `node` that is gone.
            let start = (try? FileHandle(forReadingFrom: tool))?.readData(ofLength: 100) ?? Data()
            throw String(decoding: start, as: UTF8.self).prefix { $0 != "\n" }.contains("node") ? ToolFailure.needsNode : .ended(Self.short(error.localizedDescription))
        }
        errors = LastWords(problems.fileHandleForReading)
    }

    func send(_ json: String) throws {
        do { try writer.write(contentsOf: Data((json + "\n").utf8)) } catch { throw reason() }
    }

    /// Waits for the first line that `match` accepts. `buffer` keeps what came after it.
    func line(_ buffer: inout Data, where match: (Data) -> Bool) throws -> Data {
        let handle = output.fileHandleForReading
        while true {
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[..<end])
                buffer = Data(buffer[(end + 1)...])
                if match(line) { return line }
            }
            var ready = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let count = poll(&ready, 1, Int32(max(0, end - ProcessInfo.processInfo.systemUptime) * 1000))
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                process.terminate()
                throw ToolFailure.silent(seconds: Int(timeout.rounded()))
            }
            let chunk = handle.availableData
            if chunk.isEmpty { throw reason() }
            buffer.append(chunk)
        }
    }

    /// The tool has closed its output. Its last words tell why.
    private func reason() -> ToolFailure {
        for _ in 0..<20 where process.isRunning { usleep(50_000) }
        let words = errors.text()
        func says(_ texts: String...) -> Bool { texts.contains { words.localizedCaseInsensitiveContains($0) } }
        if says("node: no such file", "node: command not found", "node: not found") { return .needsNode }
        // Without a command of this name, an old Codex takes it as a question, and needs a terminal for the answer.
        if says("unrecognized subcommand", "unknown option", "unexpected argument", "stdin is not a terminal", "raw mode is not supported") { return .tooOld }
        if !process.isRunning, words.isEmpty {
            return .ended(process.terminationReason == .uncaughtSignal ? "no reason given (signal \(process.terminationStatus))" : "no reason given (code \(process.terminationStatus))")
        }
        return .ended(words.isEmpty ? "no reason given" : Self.short(words))
    }

    /// The tools stop when their input ends.
    func finish() {
        // Closed here, because a finished `Process` can keep its pipes for a long time.
        try? writer.close()
        try? output.fileHandleForReading.close()
        errors.stop()
        let process = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        }
    }

    /// The line of a longer text that tells most, without anything that looks like a secret.
    static func short(_ text: String) -> String {
        func replace(_ text: String, _ pattern: String, _ new: String) -> String { text.replacingOccurrences(of: pattern, with: new, options: .regularExpression) }
        let plain = replace(text, #"\x1B\[[0-9;?]*[A-Za-z]"#, "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces.union(.controlCharacters)) }.filter { !$0.isEmpty }
        var line = plain.first { $0.localizedCaseInsensitiveContains("error") } ?? plain.last ?? ""
        for (pattern, new) in [
            (#"(?i)(bearer|token|secret|password|api[_-]?key|authorization|cookie)(["']?\s*[:=]\s*|\s+)\S+"#, "$1 …"),
            (#"[^\s"'<>]+@[^\s"'<>]+\.[^\s"'<>]+"#, "…"), (#"\?[^\s"']+"#, "?…"), (#"(?=[A-Za-z_-]*[0-9])[A-Za-z0-9_-]{24,}"#, "…"),
        ] { line = replace(line, pattern, new) }
        line = line.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        if line.count > 160 { line = line.prefix(160).trimmingCharacters(in: .whitespaces) + "…" }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }

    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(with: Result { try work() }) }
        }
    }
}

/// Keeps the end of what a tool writes about its problems.
private nonisolated final class LastWords: @unchecked Sendable {
    private let source: DispatchSourceRead
    private let lock = NSLock()
    private var data = Data()
    private let ended = DispatchSemaphore(value: 0)

    init(_ handle: FileHandle) {
        let file = handle.fileDescriptor
        source = DispatchSource.makeReadSource(fileDescriptor: file, queue: .global(qos: .utility))
        source.setEventHandler { [weak self] in
            var bytes = [UInt8](repeating: 0, count: 4096)
            let count = read(file, &bytes, bytes.count)
            guard let self, count > 0 else {
                self?.source.cancel()
                return
            }
            lock.withLock { self.data = Data((self.data + bytes.prefix(count)).suffix(8000)) }
        }
        // Nobody reads any more at this moment, so the file can be closed.
        source.setCancelHandler { [ended] in
            try? handle.close()
            ended.signal()
        }
        source.activate()
    }

    /// Another program that the tool has started can keep the pipe open, so this waits only a moment.
    func text() -> String {
        _ = ended.wait(timeout: .now() + 0.5)
        return lock.withLock { String(decoding: data, as: UTF8.self) }
    }

    func stop() { source.cancel() }
}
