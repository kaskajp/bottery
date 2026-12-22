import Foundation
import Testing
@testable import Quota

private struct Profiles {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    func make(_ relativePath: String, marker: String) throws -> URL {
        let folder = home.appending(path: relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: marker))
        return folder.resolvingSymlinksInPath()
    }
}

@Test func codexPrioritizesConfiguredHomeAndDeduplicatesAliases() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let personal = try profiles.make(".codex", marker: "auth.json")
    let work = try profiles.make(".codex/profiles/work", marker: "config.toml")
    try FileManager.default.createSymbolicLink(at: profiles.home.appending(path: ".codex-work"), withDestinationURL: work)
    _ = try profiles.make(".codex-other", marker: "settings.json")
    let results = Provider.codex.profiles(home: profiles.home, environment: ["CODEX_HOME": work.path])
    #expect(results.map(\.path) == [work.path, personal.path])
}

@Test func claudeFindsStandardAndNamedProfilesWithoutScanningProjects() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let personal = try profiles.make(".claude", marker: "settings.json")
    let work = try profiles.make(".claude-work", marker: ".credentials.json")
    let other = try profiles.make(".config/claude/accounts/other", marker: ".claude.json")
    _ = try profiles.make("repo/.claude", marker: "settings.json")
    let found = Provider.claude.profiles(home: profiles.home, environment: [:])
    #expect(found.map(\.path) == [personal.path, work.path, other.path])
}

@Test func unrelatedOrMissingFoldersAreNotSuggested() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    _ = try profiles.make(".config/claude", marker: "auth.json")
    #expect(Provider.claude.profiles(home: profiles.home, environment: [:]).isEmpty)
}

@Test func sharedStatusCommandRoutesReadingsToTheActiveClaudeProfile() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let standard = Claude(directory: try profiles.make(".claude", marker: "settings.json"))
    let personal = Claude(directory: try profiles.make(".claude-personal", marker: ".claude.json"))
    try FileManager.default.createSymbolicLink(
        at: personal.directory.appending(path: "settings.json"),
        withDestinationURL: standard.directory.appending(path: "settings.json")
    )
    let regularSession = try #require(personal.activeProfile(configDirectory: nil, home: profiles.home))
    let personalSession = try #require(standard.activeProfile(configDirectory: personal.directory.path))
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    try regularSession.capture(Data(#"{"rate_limits":{"seven_day":{"used_percentage":15}}}"#.utf8), at: date)
    try personalSession.capture(Data(#"{"rate_limits":{"seven_day":{"used_percentage":67}}}"#.utf8), at: date)
    #expect(try Reading.file(Data(contentsOf: standard.feed), at: date).remaining == 85)
    #expect(try Reading.file(Data(contentsOf: personal.feed), at: date).remaining == 33)
}

@Test func unrelatedClaudeSettingsCannotRedirectAReading() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let standard = Claude(directory: try profiles.make(".claude", marker: "settings.json"))
    let unrelated = try profiles.make(".claude-other", marker: "settings.json")
    #expect(standard.activeProfile(configDirectory: unrelated.path) == nil)
    #expect(standard.activeProfile(configDirectory: ".claude-other") == nil)
}

@Test func enablingThroughASymlinkAndDisablingFromAnotherProfilePreservesTheLink() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let standard = Claude(directory: try profiles.make(".claude", marker: "settings.json"))
    let personal = Claude(directory: try profiles.make(".claude-personal's folder", marker: ".claude.json"))
    let target = standard.directory.appending(path: "settings.json")
    try Data(#"{"theme":"dark"}"#.utf8).write(to: target)
    let link = personal.directory.appending(path: "settings.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    try personal.connect(executable: profiles.home.appending(path: "Bottery"))
    #expect(standard.connected)
    try standard.disconnect()
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: target)) as? [String: String] == ["theme": "dark"])
}
