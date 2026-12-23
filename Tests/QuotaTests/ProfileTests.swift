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
    try Data(#"{"hasCompletedOnboarding":true}"#.utf8).write(to: other.appending(path: ".claude.json"))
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

@Test func claudeUsesHomeStateOnlyForTheDefaultProfile() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let standard = profiles.home.appending(path: ".claude")
    try FileManager.default.createDirectory(at: standard, withIntermediateDirectories: true)
    try Data(#"{"oauthAccount":{}}"#.utf8).write(to: profiles.home.appending(path: ".claude.json"))
    _ = try profiles.make(".claude-unused", marker: ".claude.json")
    let found = Provider.claude.profiles(home: profiles.home, environment: [:])
    #expect(found.map(\.path) == [standard.resolvingSymlinksInPath().path])
}

@Test func genericConfigFilesAloneDoNotIdentifyArbitraryFolders() async throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let folder = try profiles.make("backup", marker: "settings.json")
    try Data().write(to: folder.appending(path: "config.toml"))
    #expect(await !Provider.codex.recognizesProfile(at: folder))
    #expect(await !Provider.claude.recognizesProfile(at: folder))
}

@Test func restoringSharedSettingsRemovesOnlyBotterysCommandAndPreservesTheLink() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let standard = Claude(directory: try profiles.make(".claude", marker: "settings.json"))
    let personal = Claude(directory: try profiles.make(".claude-personal's folder", marker: ".claude.json"))
    let target = standard.directory.appending(path: "settings.json")
    let link = personal.directory.appending(path: "settings.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    let path = personal.directory.path.replacingOccurrences(of: "'", with: "'\\''")
    let command = "# Bottery status line\n'/Applications/Bottery' --capture '\(path)'"
    let config: [String: Any] = ["theme": "dark", "statusLine": ["type": "command", "command": command]]
    try JSONSerialization.data(withJSONObject: config).write(to: target)
    try personal.restoreLegacyStatusLine()
    try standard.restoreLegacyStatusLine()
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: target)) as? [String: String] == ["theme": "dark"])
}

@Test func editedBotteryCommandIsLeftIntact() throws {
    let profiles = Profiles()
    defer { try? FileManager.default.removeItem(at: profiles.home) }
    let profile = Claude(directory: try profiles.make(".claude", marker: "settings.json"))
    let settings = profile.directory.appending(path: "settings.json")
    let command = "# Bottery status line\n'/Applications/Bottery' --capture '/profile' && echo 'custom'"
    let data = try JSONSerialization.data(withJSONObject: ["statusLine": ["type": "command", "command": command]])
    try data.write(to: settings)
    #expect(throws: CocoaError.self) { try profile.restoreLegacyStatusLine() }
    #expect(try Data(contentsOf: settings) == data)
}
