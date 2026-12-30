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

    @Test func tellsHowToSignIn() async throws {
        let home = try StandInHome(), work = home.url.appending(path: "work"), login = home.url.appending(path: "login")
        try FileManager.default.createDirectory(at: login, withIntermediateDirectories: true)
        let tool = try home.add(".local/bin/claude", #"""
        [ "$1" = --version ] && { echo '2.1.0 (Claude Code)'; exit; }
        read a; echo '{"type":"control_response","response":{"subtype":"success","request_id":"1"}}'
        read b; echo '{"type":"control_response","response":{"subtype":"success","request_id":"2","response":{"subscription_type":null,"rate_limits_available":false,"rate_limits":null}}}'
        """#)
        func problem(_ folder: URL?) async -> ReadFailure? {
            do { _ = try await ClaudeReader.read(places: home.places, configDirectory: folder, workDirectory: work, total: 6, turns: ToolTurns()); return nil } catch { return error as? ReadFailure }
        }
        let text = "Claude Code 2.1.0 is not signed in with a Claude plan. The Claude app has its own sign-in, which does not count here."
        #expect(await problem(nil) == ReadFailure(errorDescription: text, isSignedOut: true, command: tool + " auth login"))
        #expect(await problem(login) == ReadFailure(errorDescription: text, isSignedOut: true, command: "CLAUDE_CONFIG_DIR=\(login.path) \(tool) auth login"))

        // An account is noted, but nobody is signed in: mostly a free account. For the usual login, the note is in the home folder.
        let free = "Claude Code 2.1.0 is not signed in with a Claude plan. The account from the last sign-in probably has no paid plan. If it has one, its login may have expired. Then sign in again."
        let note = Data(#"{"numStartups":1,"oauthAccount":{"accountUuid":"1"}}"#.utf8)
        try note.write(to: login.appending(path: ".claude.json"))
        #expect(await problem(login)?.errorDescription == free)
        #expect(await problem(nil)?.errorDescription == text)
        try note.write(to: home.url.appending(path: ".claude.json"))
        #expect(await problem(nil) == ReadFailure(errorDescription: free, isSignedOut: true, command: tool + " auth login"))
    }

    @Test func onlyClaudeNeedsAPaidPlan() {
        #expect(Provider.claude.signInNote == "This needs a paid Claude plan. A free account cannot sign in here.")
        #expect([Provider.codex, .chatGPT, .gemini].allSatisfy { $0.signInNote == nil })
    }

    @Test func planWithoutLimitsIsNotAnError() throws {
        let s = try ClaudeReader.parse(line(#"{"subscription_type":"free","rate_limits_available":false,"rate_limits":null}"#), now: .now)
        #expect(s.plan == "free" && s.fiveHour == nil && s.weekly == nil)
    }

    @Test func explainsMissingLogin() {
        #expect(throws: ToolFailure.signedOut) { try ClaudeReader.parse(line(#"{"subscription_type":null,"rate_limits_available":false,"rate_limits":null}"#), now: .now) }
        #expect(throws: ToolFailure.said("answered: Unknown request. LimitBell will try again.")) {
            try ClaudeReader.parse(Data(#"{"type":"control_response","response":{"subtype":"error","request_id":"2","error":"Unknown request"}}"#.utf8), now: .now)
        }
    }

    /// Talks to a stand-in script, never to the real Claude Code.
    @Test func selectsTheLoginFolder() async throws {
        let home = try StandInHome()
        try home.add(".local/bin/claude", #"""
        read a; echo '{"type":"system"}'; echo '{"type":"control_response","response":{"request_id":"1","response":{}}}'; read b
        echo "{\"type\":\"control_response\",\"response\":{\"request_id\":\"2\",\"response\":{\"subscription_type\":\"${CLAUDE_CONFIG_DIR-default}\",\"rate_limits\":{\"five_hour\":{\"utilization\":1}}}}}"
        """#)
        let dir = home.url, work = dir.appending(path: "work")
        #expect(try await ClaudeReader.read(places: home.places, configDirectory: nil, workDirectory: work, total: 10).plan == "default")
        #expect(try await ClaudeReader.read(places: home.places, configDirectory: dir, workDirectory: work, total: 10).plan == dir.path)
    }
}
