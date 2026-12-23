import Foundation
import Testing
@testable import Quota

private let now = Date(timeIntervalSince1970: 1_800_000_000)

@Test func combinedUsesTightestWindowAndCountsEachAccountOnce() throws {
    let codex = try Reading.codex(Data(#"""
    {"accountId":"A","rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":1440},
    "secondary":{"usedPercent":80,"windowDurationMins":10080}}}
    """#.utf8), at: now)
    let claude = try Reading([
        Window(minutes: 300, used: 40, reset: 1800000050),
        Window(minutes: 10080, used: 13, reset: nil)
    ], updated: now)
    #expect(codex.windows.map(\.remaining) == [95, 20])
    #expect(Reading.combined([codex, claude, codex]) == 40)
    let weekly = Reading.contributions([codex, claude, codex], minutes: 10080)
    #expect(weekly.map(\.index) == [0, 1])
    #expect(weekly.map(\.remaining) == [20, 87])
    let session = Reading.contributions([codex, claude, codex], minutes: 300)
    #expect(session.map(\.index) == [1])
    #expect(session.map(\.remaining) == [60])
    #expect(Reading.combined([]) == nil)
}

@Test func countdownHandlesMissingAndElapsedResets() throws {
    let unknown = try Window(minutes: 300, used: 0, reset: nil)
    #expect(unknown.resetCountdown(at: now) == nil)
    let limit = try Window(minutes: 300, used: 65, reset: now.timeIntervalSince1970 + 90)
    #expect(limit.resetCountdown(at: now) != limit.resetCountdown(at: now.addingTimeInterval(60)))
    #expect(limit.resetCountdown(at: now.addingTimeInterval(60)) == "Resets in <1m")
    #expect(limit.resetCountdown(at: now.addingTimeInterval(90)) == "Resetting…")
}

@Test func weeklyOnlyAccountDoesNotInventDailyAllowance() throws {
    let response = Data(#"{"rateLimits":{"primary":{"windowDurationMins":10080,"usedPercent":2},"secondary":null}}"#.utf8)
    let reading = try Reading.codex(response, at: now)
    #expect(reading.windows.map(\.name) == ["Weekly"])
    #expect(reading.remaining == 98)
}

@Test func disabledUsageIsNotReportedAsAvailable() throws {
    let response = Data(#"{"ordinaryUsageAllowed":false,"rateLimits":{"primary":{"usedPercent":10}}}"#.utf8)
    #expect(try Reading.codex(response, at: now).remaining == 0)
}

@Test func resetOrOldSamplesCannotInflateBalance() throws {
    let reading = try Reading([Window(minutes: 1440, used: 0.5, reset: 1800000010)], updated: now)
    #expect(try reading.current(at: now).remaining == 99.5)
    #expect(throws: ReadingError.stale) { try reading.current(at: now.addingTimeInterval(10)) }
    let old = try Reading([Window(minutes: 300, used: 0, reset: nil)], updated: now)
    #expect(throws: ReadingError.stale) { try old.current(at: now.addingTimeInterval(3600)) }
}

@Test func claudeKeepsWeeklyLimitOvernightUntilItsOwnReset() throws {
    let reading = try Reading([
        Window(minutes: 300, used: 99, reset: 1800018000),
        Window(minutes: 10080, used: 75, reset: 1800064800)
    ], updated: now)
    let fresh = try reading.claudeSnapshot(at: now)
    #expect(!fresh.isLastKnown)
    #expect(fresh.remaining == 1)

    let overnight = try reading.claudeSnapshot(at: now.addingTimeInterval(15 * 3600))
    #expect(overnight.isLastKnown)
    #expect(overnight.updated == now)
    #expect(overnight.remaining == 25)
    #expect(Reading.combined([overnight], minutes: 300) == nil)
    #expect(Reading.combined([overnight], minutes: 10080) == 25)
    #expect(throws: ReadingError.stale) {
        try reading.claudeSnapshot(at: now.addingTimeInterval(18 * 3600))
    }
}

@Test func claudeUsesTheHourlyCutoffOnlyWhenResetIsUnknown() throws {
    let reading = try Reading([
        Window(minutes: 300, used: 10, reset: nil),
        Window(minutes: 10080, used: 87, reset: 1800100000)
    ], updated: now)
    #expect(try reading.claudeSnapshot(at: now.addingTimeInterval(3599)).windows.map(\.minutes) == [300, 10080])
    let lastKnown = try reading.claudeSnapshot(at: now.addingTimeInterval(3600))
    #expect(lastKnown.windows.map(\.minutes) == [10080])
    #expect(lastKnown.isLastKnown)
    #expect(throws: ReadingError.stale) { try reading.current(at: now.addingTimeInterval(3600)) }
}

@Test func invalidOrMissingWindowsAreNotFullAccounts() {
    #expect(throws: ReadingError.invalid) { try Reading([], updated: now) }
    #expect(throws: ReadingError.invalid) { try Window(minutes: 1440, used: -1, reset: nil) }
}

@Test func windowAverageExcludesProfilesWithoutThatDuration() throws {
    let first = try Reading([
        Window(minutes: 10080, used: 24, reset: nil),
        Window(minutes: 300, used: 90, reset: nil)
    ], updated: now)
    let second = try Reading([Window(minutes: 10080, used: 14, reset: nil)], updated: now)
    #expect(Reading.combined([first, second], minutes: 10080) == 81)
    #expect(Reading.combined([first, second], minutes: 300) == 10)
    #expect(Reading.combined([first, second], minutes: 1440) == nil)
}

@Test func disabledUsageWithoutAPlanWindowCannotEstablishACodexAccount() {
    let response = Data(#"{"ordinaryUsageAllowed":false,"rateLimits":{"primary":null,"secondary":null}}"#.utf8)
    #expect(throws: ReadingError.noPlanLimits) { try Reading.codex(response, at: now) }
}
