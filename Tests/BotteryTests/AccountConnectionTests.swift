import Foundation
@testable import Quota
import Testing
@testable import Bottery

@MainActor
final class AccountConnectionTests {
    private let defaults = UserDefaults(suiteName: "BotteryTests.\(UUID())")!
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let draft: Account
    private let weekly = Data(#"{"is_error":false,"result":"Current week: 100% used"}"#.utf8)

    init() throws {
        draft = Account(provider: .claude, name: "Work", path: root.appending(path: "work").path)
        for name in ["work", "personal"] {
            let folder = root.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: folder.appending(path: ".credentials.json"))
        }
        try Data().write(to: root.appending(path: "auth.json"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @Test(arguments: Provider.allCases)
    func unrelatedFolderIsRejectedBeforeCheckingUsage(_ provider: Provider) async throws {
        let folder = root.appending(path: "backup")
        try FileManager.default.createDirectory(at: folder.appending(path: "sessions"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(path: "projects"), withIntermediateDirectories: true)
        try Data(#"{"userID":"generated"}"#.utf8).write(to: folder.appending(path: ".claude.json"))
        let monitor = Monitor(defaults: defaults)
        let account = Account(provider: provider, name: "", path: folder.path)
        await #expect(throws: Monitor.ConnectionError.unrecognizedProfile(provider)) {
            try await monitor.add(account) { _ in throw ReadingError.login }
        }
        #expect(try Account.saved(in: defaults) == nil)
    }

    @Test(arguments: Provider.allCases)
    func otherProvidersProfileIsRejected(_ provider: Provider) async {
        let monitor = Monitor(defaults: defaults)
        let path = provider == .codex ? draft.path : root.path
        let account = Account(provider: provider, name: "", path: path)
        await #expect(throws: Monitor.ConnectionError.unrecognizedProfile(provider)) {
            try await monitor.add(account) { _ in throw ReadingError.noPlanLimits }
        }
    }

    @Test func noPlanLimitsLeaveSavedProfilesAndWarningUnchanged() async throws {
        let existing = Account(provider: .codex, name: "Personal", path: "~/.codex")
        defaults.set(try JSONEncoder().encode([existing]), forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        do {
            try await monitor.add(draft) { _ in throw ReadingError.noPlanLimits }
            Issue.record("An account without plan limits was accepted")
        } catch ReadingError.noPlanLimits {}
        #expect(try Account.saved(in: defaults) == [existing])
        #expect(monitor.accounts == [existing])
        #expect(monitor.reportingWarning == nil)
    }

    @Test func failedCheckCanBeRetriedWithAnExhaustedWeeklyPlan() async throws {
        let monitor = Monitor(defaults: defaults)
        do {
            try await monitor.add(draft) { _ in throw ReadingError.timedOut }
            Issue.record("An account was saved before verification")
        } catch ReadingError.timedOut {}
        #expect(try Account.saved(in: defaults) == nil)
        try await monitor.add(draft) { _ in
            try Claude.parseUsage(weekly, at: Date(timeIntervalSince1970: 1_800_000_000))
        }
        let saved = try #require(try Account.saved(in: defaults)?.first)
        #expect(saved.id == draft.id)
        #expect(monitor.readings[saved.id]?.remaining == 0)
        #expect(monitor.reportingWarning == nil)
    }

    @Test func cancelledCheckCannotAddAnAccountAfterLeavingTheForm() async throws {
        let monitor = Monitor(defaults: defaults)
        let task = Task {
            try await monitor.add(draft) { _ in
                try Claude.parseUsage(weekly, at: Date(timeIntervalSince1970: 1_800_000_000))
            }
        }
        task.cancel()
        do {
            try await task.value
            Issue.record("Cancelled connection was saved")
        } catch is CancellationError {}
        #expect(monitor.accounts.isEmpty)
        #expect(try Account.saved(in: defaults) == nil)
    }

    @Test func missingReadingFromAnExistingAccountShowsWarning() async throws {
        defaults.set(try JSONEncoder().encode([draft]), forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        await monitor.refresh { _ in throw ReadingError.noPlanLimits }
        #expect(monitor.reportingWarning?.contains(draft.displayName) == true)
        #expect(monitor.accounts == [draft])
    }

    @Test func openingOnlyChecksAccountsOlderThanOneMinute() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let monitor = Monitor(defaults: defaults)
        let other = Account(provider: .codex, name: "Personal", path: root.path)
        try await monitor.add(draft) { _ in try Claude.parseUsage(weekly, at: start) }
        try await monitor.add(other) { _ in try Claude.parseUsage(weekly, at: start.addingTimeInterval(30)) }

        await monitor.refresh(.dropdownOpened, at: start.addingTimeInterval(60)) { _ in
            Issue.record("Refreshed a reading at or below the one-minute threshold")
            throw ReadingError.timedOut
        }
        let next = start.addingTimeInterval(61)
        let fresh = try Claude.parseUsage(weekly, at: next)
        await monitor.refresh(.dropdownOpened, at: next) { _ in
            return fresh
        }
        #expect(monitor.readings[draft.id]?.updated == next)
        #expect(monitor.readings[other.id]?.updated == start.addingTimeInterval(30))
        await monitor.refresh(.dropdownOpened, at: next.addingTimeInterval(1)) { _ in
            Issue.record("Reopening immediately should reuse both readings")
            throw ReadingError.timedOut
        }
    }

    @Test func openingDuringAnActiveCheckReusesItsResult() async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(try JSONEncoder().encode([draft]), forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        let fresh = try Claude.parseUsage(weekly, at: start)
        await monitor.refresh(.scheduled, at: start) { account in
            if await monitor.readings[account.id] != nil {
                Issue.record("Opening during a check triggered a second request")
                return fresh
            }
            await monitor.refresh(.dropdownOpened, at: start.addingTimeInterval(1)) { _ in
                Issue.record("Started a concurrent request for the same account")
                return fresh
            }
            return fresh
        }
        #expect(monitor.readings[draft.id]?.updated == start)
    }

    @Test func openingRetriesUnavailableAccountsWithoutRepeatedChecks() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        defaults.set(try JSONEncoder().encode([draft]), forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        await monitor.refresh(.scheduled, at: start) { _ in throw ReadingError.timedOut }
        await monitor.refresh(.dropdownOpened, at: start.addingTimeInterval(5)) { _ in
            Issue.record("Retried immediately after a failed check")
            throw ReadingError.timedOut
        }
        #expect(monitor.reportingWarning != nil)
        let retry = start.addingTimeInterval(61)
        let fresh = try Claude.parseUsage(weekly, at: retry)
        await monitor.refresh(.dropdownOpened, at: retry) { _ in fresh }
        #expect(monitor.readings[draft.id]?.updated == retry)
        #expect(monitor.reportingWarning == nil)
    }

    @Test func backgroundChecksWaitFiveMinutesAndWakeChecksImmediately() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let monitor = Monitor(defaults: defaults)
        try await monitor.add(draft) { _ in try Claude.parseUsage(weekly, at: start) }
        await monitor.refresh(.scheduled, at: start.addingTimeInterval(299)) { _ in
            Issue.record("Background check ran before five minutes")
            throw ReadingError.timedOut
        }
        let scheduled = try Claude.parseUsage(weekly, at: start.addingTimeInterval(300))
        await monitor.refresh(.scheduled, at: scheduled.updated) { _ in scheduled }
        #expect(monitor.readings[draft.id]?.updated == scheduled.updated)
        let wake = try Claude.parseUsage(weekly, at: start.addingTimeInterval(301))
        await monitor.refresh(.immediate, at: wake.updated) { _ in wake }
        #expect(monitor.readings[draft.id]?.updated == wake.updated)
    }

    @Test func legacyProfileUsesAutomaticAndWakeRefreshDespiteOldOptOut() async throws {
        let saved = Data(#"""
        [{"id":"\#(draft.id)","provider":"Claude","name":"Work","path":"\#(draft.path)","claudeEnabled":true,"claudeAutoRefresh":false}]
        """#.utf8)
        defaults.set(saved, forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        let reading = try Claude.parseUsage(weekly, at: Date())
        await monitor.refresh(.scheduled) { _ in reading }
        #expect(monitor.readings[draft.id]?.remaining == 0)
        await monitor.refresh { _ in throw ReadingError.timedOut }
        #expect(monitor.readings[draft.id]?.isLastKnown == true)
    }

    @Test func upgradeRestoresThePreviousCommandAndAllowsRemoval() throws {
        defaults.set(try JSONEncoder().encode([draft]), forKey: "accounts")
        let settings = draft.url.appending(path: "settings.json")
        let command = "# Bottery status line\n'/Applications/Bottery' --capture '\(draft.path)' --pipe | (\ncat\necho done\n)"
        let config: [String: Any] = ["theme": "dark", "statusLine": ["type": "command", "command": command, "padding": 1]]
        try JSONSerialization.data(withJSONObject: config).write(to: settings)

        let monitor = Monitor(defaults: defaults)
        let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? NSDictionary
        #expect(restored == ["theme": "dark", "statusLine": ["type": "command", "command": "cat\necho done", "padding": 1]])
        try monitor.remove(draft)
        #expect(try Account.saved(in: defaults)?.isEmpty == true)
    }

    @Test func unlabeledProfilesStayDistinctWhenReopenedAndPinned() async throws {
        let monitor = Monitor(defaults: defaults)
        let paths = [draft.url, root.appending(path: "personal")]
        for path in paths {
            let profile = Account(provider: .claude, name: "  ", path: path.path)
            try await monitor.add(profile) { _ in
                try Claude.parseUsage(weekly, at: Date(timeIntervalSince1970: 1_800_000_000))
            }
        }
        let saved = try #require(try Account.saved(in: defaults))
        #expect(saved.map(\.displayName) == ["Claude", "Claude · Account 2"])
        for account in saved {
            let limit = try #require(monitor.pins.individual[account.id]?.first)
            monitor.pinned = limit.id
            #expect(monitor.pins.selected?.id == limit.id)
            #expect(monitor.title == "0%")
        }
    }

    @Test func legacyAccountPinStaysOnTheSameWindowAfterRestart() async throws {
        defaults.set(try JSONEncoder().encode([draft]), forKey: "accounts")
        defaults.set(draft.id.uuidString, forKey: "pinned")
        let monitor = Monitor(defaults: defaults)
        await monitor.refresh { _ in
            try Claude.parseUsage(Data(#"{"is_error":false,"result":"Current session: 6% used\nCurrent week: 9% used"}"#.utf8), at: Date())
        }
        #expect(monitor.title == "91%")

        let reopened = Monitor(defaults: defaults)
        await reopened.refresh { _ in
            try Claude.parseUsage(Data(#"{"is_error":false,"result":"Current session: 30% used\nCurrent week: 10% used"}"#.utf8), at: Date())
        }
        #expect(reopened.title == "90%")
    }

    @Test func movingAccountsPersistsOrderAndKeepsReadingsAndPinWithTheirProfiles() async throws {
        let other = Account(provider: .claude, name: "Personal", path: root.appending(path: "personal").path)
        let codex = Account(provider: .codex, name: "ChatGPT", path: root.path)
        defaults.set(try JSONEncoder().encode([codex, draft, other]), forKey: "accounts")
        let monitor = Monitor(defaults: defaults)
        let workID = draft.id
        await monitor.refresh { account in
            let used = account.id == workID ? 20 : 60
            let window = try Window(minutes: 10080, used: Double(used), reset: nil)
            return try Reading([window], updated: Date())
        }
        let limit = try #require(monitor.pins.individual[workID]?.first)
        monitor.pinned = limit.id
        try monitor.moveAccounts(fromOffsets: [1], toOffset: 3)
        #expect(monitor.accounts == [codex, other, draft])
        #expect(monitor.title == "80%")
        #expect(monitor.pins.combined.first?.remaining == 160.0 / 3)
        try monitor.moveAccounts(fromOffsets: [2], toOffset: 0)
        let reopened = Monitor(defaults: defaults)
        #expect(reopened.accounts == [draft, codex, other])
        #expect(reopened.pinned == limit.id)
    }

    @Test func renamingPreservesTheConnectedProfileAndPinnedReading() async throws {
        let monitor = Monitor(defaults: defaults)
        let other = Account(provider: .claude, name: "", path: root.appending(path: "personal").path)
        for profile in [other, draft] {
            try await monitor.add(profile) { _ in
                try Claude.parseUsage(weekly, at: Date(timeIntervalSince1970: 1_800_000_000))
            }
        }
        let limit = try #require(monitor.pins.individual[draft.id]?.first)
        monitor.pinned = limit.id
        var expected = monitor.accounts
        expected[1].name = "Studio"
        try monitor.rename(draft.id, to: " Studio ")
        #expect(monitor.pins.selected?.id == limit.id)
        #expect(monitor.title == "0%")
        #expect(Monitor(defaults: defaults).accounts == expected)

        try monitor.rename(draft.id, to: "")
        #expect(monitor.accounts[1].name == "Account 2")
        #expect(monitor.pins.selected?.id == limit.id)
    }

    @Test(arguments: [
        ("relative/path", Monitor.ConnectionError.relativePath),
        (FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path, .missingFolder),
        (#filePath, .notFolder)
    ])
    func invalidPathsExplainWhyTheAccountCannotBeAdded(path: String, reason: Monitor.ConnectionError) async {
        let monitor = Monitor(defaults: defaults)
        let account = Account(provider: .claude, name: "", path: path)
        await #expect(throws: reason) {
            try await monitor.add(account) { _ in throw ReadingError.timedOut }
        }
    }

    @Test func manualPathResolvesTilde() {
        let manual = Account(provider: .claude, name: "", path: "~/")
        #expect(manual.url.path == FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path)
    }

    @Test func manualPathRejectsAnAlreadyConnectedFolder() async throws {
        let monitor = Monitor(defaults: defaults)
        let manual = Account(provider: .codex, name: "", path: root.path)
        try await monitor.add(manual) { _ in
            try Claude.parseUsage(weekly, at: Date(timeIntervalSince1970: 1_800_000_000))
        }
        let duplicate = Account(provider: .codex, name: "", path: root.resolvingSymlinksInPath().path)
        do {
            try await monitor.add(duplicate) { _ in throw ReadingError.timedOut }
            Issue.record("The same folder was connected twice")
        } catch Monitor.ConnectionError.duplicate {}
    }
}
