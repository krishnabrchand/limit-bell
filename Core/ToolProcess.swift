import Foundation

nonisolated struct ReadFailure: LocalizedError, Equatable { var errorDescription: String? }

/// Runs a provider's own command-line tool and exchanges lines of JSON with it.
/// The tool uses its own login. LimitBell never sees or reads it.
nonisolated struct ToolProcess {
    let name: String
    private let process = Process()
    private let output = Pipe()
    private let writer: FileHandle
    private let watchdog: DispatchWorkItem

    static func find(_ candidates: [String]) -> URL? {
        candidates.map { ($0 as NSString).expandingTildeInPath }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(filePath: $0) }
    }

    /// `environment` adds to the current one; nil removes a variable.
    init(name: String, tool: URL, arguments: [String], environment changes: [String: String?], directory: URL, timeout: TimeInterval) throws {
        self.name = name
        let input = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // Apps start with a short PATH; a tool installed with npm needs to find node.
        environment["PATH"] = "\(tool.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        for (key, value) in changes { environment[key] = value }
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        writer = input.fileHandleForWriting
        // A tool that stops early must give an error, not end LimitBell.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let process = process
        watchdog = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
    }

    func send(_ json: String) throws {
        do { try writer.write(contentsOf: Data((json + "\n").utf8)) } catch {
            throw ReadFailure(errorDescription: "\(name) stopped before it answered.")
        }
    }

    /// Waits for the first line that `match` accepts. `buffer` keeps what came after it.
    func line(_ buffer: inout Data, where match: (Data) -> Bool) throws -> Data {
        while true {
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[..<end])
                buffer = Data(buffer[(end + 1)...])
                if match(line) { return line }
            }
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { throw ReadFailure(errorDescription: "\(name) did not answer. Update \(name) and make sure that you are signed in.") }
            buffer.append(chunk)
        }
    }

    /// The tools stop when their input ends.
    func finish() {
        watchdog.cancel()
        try? writer.close()
        let process = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { process.terminate() } }
    }

    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(with: Result { try work() }) }
        }
    }
}
