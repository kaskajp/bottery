import Foundation
import Testing
@testable import Quota

private let now = Date(timeIntervalSince1970: 1_800_000_000)

@Test func combinedUsesTightestWindowAndCountsEachAccountOnce() throws {
    let codex = try Reading.codex(Data(#"""
    {"accountId":"A","rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":1440},
    "secondary":{"usedPercent":80,"windowDurationMins":10080}}}
    """#.utf8), at: now)
    let claude = try Reading.claude(Data(#"""
    {"rate_limits":{"five_hour":{"used_percentage":40,"resets_at":1800000050},
    "seven_day":{"used_percentage":13},"spend_limit":{"used_usd":20}}}
    """#.utf8), at: now)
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
    let data = Data(#"[{"minutes":1440,"usedPercent":0.5,"resetsAt":1800000010}]"#.utf8)
    let reading = try Reading.file(data, at: now)
    #expect(try reading.current(at: now).remaining == 99.5)
    #expect(throws: ReadingError.stale) { try reading.current(at: now.addingTimeInterval(10)) }
    let old = try Reading.file(Data(#"[{"minutes":300,"usedPercent":0}]"#.utf8), at: now)
    #expect(throws: ReadingError.stale) { try old.current(at: now.addingTimeInterval(3600)) }
}

@Test func claudeKeepsWeeklyLimitOvernightUntilItsOwnReset() throws {
    let payload = Data(#"""
    {"rate_limits":{"five_hour":{"used_percentage":99,"resets_at":1800018000},
    "seven_day":{"used_percentage":75,"resets_at":1800064800}}}
    """#.utf8)
    let feed = try Reading.claude(payload, at: now).export()
    let reading = try Reading.file(feed, at: now)
    let fresh = try reading.claudeSnapshot(at: now)
    #expect(!fresh.isLastKnown)
    #expect(fresh.remaining == 1)

    let overnight = try reading.claudeSnapshot(at: now.addingTimeInterval(15 * 3600))
    #expect(overnight.isLastKnown)
    #expect(overnight.updated == now)
    #expect(overnight.remaining == 25)
    #expect(Reading.combined([overnight], minutes: 300) == nil)
    #expect(Reading.combined([overnight], minutes: 10080) == 25)
    #expect(throws: ReadingError.claudeExpired) {
        try reading.claudeSnapshot(at: now.addingTimeInterval(18 * 3600))
    }
}

@Test func claudeUsesTheHourlyCutoffOnlyWhenResetIsUnknown() throws {
    let data = Data(#"[{"minutes":300,"usedPercent":10},{"minutes":10080,"usedPercent":87,"resetsAt":1800100000}]"#.utf8)
    let reading = try Reading.file(data, at: now)
    #expect(try reading.claudeSnapshot(at: now.addingTimeInterval(3599)).windows.map(\.minutes) == [300, 10080])
    let lastKnown = try reading.claudeSnapshot(at: now.addingTimeInterval(3600))
    #expect(lastKnown.windows.map(\.minutes) == [10080])
    #expect(lastKnown.isLastKnown)
    #expect(throws: ReadingError.stale) { try reading.current(at: now.addingTimeInterval(3600)) }
}

@Test func invalidOrMissingWindowsAreNotFullAccounts() {
    #expect(throws: ReadingError.invalid) { try Reading.file(Data("[]".utf8), at: now) }
    #expect(throws: ReadingError.invalid) {
        try Reading.file(Data(#"[{"minutes":1440,"usedPercent":-1}]"#.utf8), at: now)
    }
}

@Test func claudeIntegrationPreservesExistingCommandAndFiltersPrivateFields() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "'s test")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let settings = folder.appending(path: "settings.json")
    let original = Data(#"{"theme":"dark","statusLine":{"type":"command","command":"cat; echo done","padding":1}}"#.utf8)
    try original.write(to: settings)
    let source = Claude(directory: folder)
    try source.connect(executable: folder.appending(path: "Bottery"))
    #expect(source.connected)
    let payload = Data(#"{"session_id":"private","rate_limits":{"five_hour":{"used_percentage":18.5,"resets_at":1800000600}}}"#.utf8)
    try source.capture(payload, at: now)
    let saved = try Data(contentsOf: source.feed)
    #expect(!String(decoding: saved, as: UTF8.self).contains("private"))
    let reading = try Reading.file(saved, at: now)
    #expect(reading.remaining == 81.5)
    #expect(reading.windows.first?.reset == now.addingTimeInterval(600))
    try source.disconnect()
    #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? NSDictionary == JSONSerialization.jsonObject(with: original) as? NSDictionary)
}


@Test func windowAverageExcludesProfilesWithoutThatDuration() throws {
    let first = try Reading.file(Data(#"[{"minutes":10080,"usedPercent":24},{"minutes":300,"usedPercent":90}]"#.utf8), at: now)
    let second = try Reading.file(Data(#"[{"minutes":10080,"usedPercent":14}]"#.utf8), at: now)
    #expect(Reading.combined([first, second], minutes: 10080) == 81)
    #expect(Reading.combined([first, second], minutes: 300) == 10)
    #expect(Reading.combined([first, second], minutes: 1440) == nil)
}
