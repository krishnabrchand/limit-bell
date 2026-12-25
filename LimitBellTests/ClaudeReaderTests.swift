import Foundation
import Testing

@MainActor struct ClaudeReaderTests {
    func line(_ response: String) -> Data {
        Data(#"{"type":"control_response","response":{"subtype":"success","request_id":"2","response":\#(response)}}"#.utf8)
    }

    @Test func parsesLimits() throws {
        let s = try ClaudeReader.parse(line(#"{"subscription_type":"team","rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":16,"resets_at":"2026-12-25T12:50:00+00:00","limit_dollars":null},"seven_day":{"utilization":3,"resets_at":"2026-12-25T11:00:00.332374+00:00"},"seven_day_opus":null}}"#), now: .now)
        #expect(s.fiveHour == UsageWindow(usedPercentage: 16, resetsAt: date(2026, 12, 25, 13, 50)))
        #expect(abs(s.weekly!.resetsAt!.timeIntervalSince(date(2026, 12, 25, 12, 0))) < 1)
        #expect(s.plan == "team")
    }

    @Test func windowThatHasNotStarted() throws {
        let s = try ClaudeReader.parse(line(#"{"subscription_type":"pro","rate_limits":{"five_hour":{"utilization":0,"resets_at":null},"seven_day":null}}"#), now: .now)
        #expect(s.fiveHour == UsageWindow(usedPercentage: 0, resetsAt: nil))
        // It replaces the finished window, and a new window replaces it.
        let old = UsageSnapshot(capturedAt: .distantPast, fiveHour: .init(usedPercentage: 80, resetsAt: .distantPast))
        #expect(old.merging(s).fiveHour?.usedPercentage == 0)
        let next = UsageSnapshot(capturedAt: .distantFuture, fiveHour: .init(usedPercentage: 1, resetsAt: .distantFuture))
        #expect(s.merging(next).fiveHour?.usedPercentage == 1)
    }

    @Test func planWithoutLimitsIsNotAnError() throws {
        let s = try ClaudeReader.parse(line(#"{"subscription_type":"free","rate_limits_available":false,"rate_limits":null}"#), now: .now)
        #expect(s.plan == "free" && s.fiveHour == nil && s.weekly == nil)
    }

    @Test func explainsMissingLogin() {
        #expect(throws: ReadFailure.self) { try ClaudeReader.parse(line(#"{"subscription_type":null,"rate_limits_available":false,"rate_limits":null}"#), now: .now) }
        #expect(throws: ReadFailure(errorDescription: "Claude Code: Unknown request")) {
            try ClaudeReader.parse(Data(#"{"type":"control_response","response":{"subtype":"error","request_id":"2","error":"Unknown request"}}"#.utf8), now: .now)
        }
    }

    /// Talks to a stand-in script, never to the real Claude Code.
    @Test func selectsTheLoginFolder() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "claude-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tool = dir.appending(path: "claude")
        try Data(#"""
        #!/bin/sh
        read a; echo '{"type":"system"}'; echo '{"type":"control_response","response":{"request_id":"1","response":{}}}'; read b
        echo "{\"type\":\"control_response\",\"response\":{\"request_id\":\"2\",\"response\":{\"subscription_type\":\"${CLAUDE_CONFIG_DIR-default}\",\"rate_limits\":{\"five_hour\":{\"utilization\":1}}}}}"
        """#.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let work = dir.appending(path: "work")
        #expect(try await ClaudeReader.read(tool: tool, configDirectory: nil, workDirectory: work, timeout: 10).plan == "default")
        #expect(try await ClaudeReader.read(tool: tool, configDirectory: dir, workDirectory: work, timeout: 10).plan == dir.path)
    }
}
