import Foundation
import Testing
@testable import Quota

@Test func savedSelectionFollowsAMoveAndReadsNewData() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "before.json")
    let moved = folder.appending(path: "after.json")
    try Data(#"[{"minutes":300,"usedPercent":15}]"#.utf8).write(to: file)
    let bookmark = try UsageFile.bookmark(for: file)
    try FileManager.default.moveItem(at: file, to: moved)
    let restored = try UsageFile(bookmark: bookmark)
    #expect(restored.path == moved.resolvingSymlinksInPath().path)
    #expect(restored.reading.remaining == 85)

    try Data(#"[{"minutes":300,"usedPercent":40}]"#.utf8).write(to: moved, options: .atomic)
    let updated = try UsageFile(bookmark: restored.bookmark)
    #expect(updated.reading.remaining == 60)
}

@Test func missingAccessRequiresASelectionInsteadOfReadingAnOldPath() {
    #expect(throws: UsageFile.AccessError.chooseAgain) { try UsageFile(bookmark: Data()) }
}

@Test func sampleUsageReportsRemainingDailyAndWeeklyLimits() throws {
    let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Examples/usage.json")
    let reading = try UsageFile.read(sample)
    #expect(Reading.combined([reading], minutes: 1440) == 65)
    #expect(Reading.combined([reading], minutes: 10080) == 39)
}
