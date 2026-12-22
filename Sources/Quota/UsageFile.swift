import Foundation

package struct UsageFile: Sendable {
    package let path: String
    package let bookmark: Data
    package let reading: Reading

    package enum AccessError: LocalizedError {
        case chooseAgain

        package var errorDescription: String? {
            "Can’t access the usage file. Choose it again in Manage accounts."
        }
    }

    package static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    package init(bookmark: Data) throws {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark,
                                 options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { throw AccessError.chooseAgain }
        defer { url.stopAccessingSecurityScopedResource() }

        path = url.standardizedFileURL.resolvingSymlinksInPath().path
        self.bookmark = stale ? try Self.bookmark(for: url) : bookmark
        reading = try Self.read(url)
    }

    package static func read(_ url: URL) throws -> Reading {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
              info.isRegularFile == true, let date = info.contentModificationDate,
              let data = try? Data(contentsOf: url) else { throw AccessError.chooseAgain }
        return try Reading.file(data, at: date)
    }
}
