import Foundation
import Testing
@testable import Quota

private let checked = Date(timeIntervalSince1970: 1_797_928_200)

private func report(_ text: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["is_error": false, "local_command": "usage", "result": text])
}

@Test func readsPlanLimitsAndIgnoresModelQuotasAndAdvice() throws {
    let data = try report("""
        Current session: 10% used · 4h 26m of 5h · resets Dec 22 at 11am (Europe/Stockholm)
        Current week (all models): 1% used · resets Dec 29 at 10am (Europe/Stockholm)
        Current week (Fable): 98% used · resets Dec 29 at 10am (Europe/Stockholm)
        Last 24h · 364 requests · 18 sessions
          50%  Start fresh
        """)
    let reading = try Claude.parseUsage(data, at: checked)
    #expect(reading.windows.map(\.remaining) == [90, 99])
    #expect(reading.windows.map(\.reset) == [
        Date(timeIntervalSince1970: 1_797_933_600), Date(timeIntervalSince1970: 1_798_534_800)
    ])
}

@Test func weeklyOnlyReportHandlesYearRolloverAndHalfHourZones() throws {
    let data = try report("Current week (all models): 94% used · day 6 of 7 · resets Jan 1 at 12:15am (Asia/Kolkata)")
    let date = try #require(ISO8601DateFormatter().date(from: "2026-12-30T14:00:00Z"))
    let reading = try Claude.parseUsage(data, at: date)
    #expect(reading.windows.map(\.minutes) == [10080])
    #expect(reading.remaining == 6)
    #expect(reading.windows[0].reset == ISO8601DateFormatter().date(from: "2026-12-31T18:45:00Z"))
}

@Test func unknownResetFormatDoesNotInventAResetDate() throws {
    let data = try report("Current day: 84.5% used · resets tomorrow")
    let reading = try Claude.parseUsage(data, at: checked)
    #expect(reading.windows.first?.reset == nil)
    #expect(reading.remaining == 15.5)
}

@Test func costOnlyAndFailedReportsCannotSubstituteForPlanLimits() throws {
    let cost = try report("Estimated cost: $0.0000\nUsage: 0 input, 0 output\nCurrent week (Sonnet): 0% used")
    #expect(throws: ReadingError.noPlanLimits) { try Claude.parseUsage(cost, at: checked) }
    let failure = Data(#"{"is_error":true,"result":"Current session: 0% used"}"#.utf8)
    #expect(throws: ClaudeUsageError.unavailable) { try Claude.parseUsage(failure, at: checked) }
    let invalid = try report("Current session: 101% used")
    #expect(throws: ReadingError.invalid) { try Claude.parseUsage(invalid, at: checked) }
}

@Test func refreshFailurePreservesAgeAndExpiresEachWindowSeparately() throws {
    let data = try report("""
        Current session: 89% used · resets Dec 22 at 11am (Europe/Stockholm)
        Current week: 22% used · resets Dec 29 at 10am (Europe/Stockholm)
        """)
    let reading = try Claude.parseUsage(data, at: checked)
    let cached = try reading.claudeSnapshot(at: checked.addingTimeInterval(300), refreshFailed: true)
    #expect(cached.isLastKnown)
    #expect(cached.updated == checked)
    #expect(try cached.claudeSnapshot(at: checked.addingTimeInterval(330)).isLastKnown)
    #expect(try cached.claudeSnapshot(at: Date(timeIntervalSince1970: 1_797_933_600)).remaining == 78)
}

@Test func usageUsesSelectedProfileWithoutInheritingAnotherLogin() throws {
    let home = URL(fileURLWithPath: "/Users/example")
    let env = ["CLAUDE_CONFIG_DIR": "/other", "CLAUDE_CODE_OAUTH_TOKEN": "override", "ANTHROPIC_API_KEY": "override"]
    let cli = home.appending(path: ".local/bin/claude")
    let standard = Claude(directory: home.appending(path: ".claude"))
    let custom = Claude(directory: home.appending(path: "Work Profiles/Claude"))
    let first = try #require(standard.usageProcess(executable: cli, home: home, environment: env).environment)
    let second = try #require(custom.usageProcess(executable: cli, home: home, environment: env).environment)
    #expect(first["CLAUDE_CONFIG_DIR"] == nil)
    #expect(second["CLAUDE_CONFIG_DIR"] == custom.directory.path)
    #expect(first["CLAUDE_CODE_OAUTH_TOKEN"] == nil)
    #expect(second["ANTHROPIC_API_KEY"] == nil)
}
