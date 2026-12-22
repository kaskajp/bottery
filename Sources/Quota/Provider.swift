import Foundation

package enum Provider: String, Codable, CaseIterable, Sendable {
    case codex = "ChatGPT", claude = "Claude", custom = "JSON file"

    private var profileFolder: String {
        switch self {
        case .codex: "codex"
        case .claude: "claude"
        case .custom: ""
        }
    }

    package var location: String { self == .custom ? "" : "~/.\(profileFolder)" }

    package func profiles(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [URL] {
        let variable: String
        let markers: [String]
        switch self {
        case .codex:
            variable = "CODEX_HOME"
            markers = ["auth.json", "config.toml", "sessions"]
        case .claude:
            variable = "CLAUDE_CONFIG_DIR"
            markers = ["settings.json", ".credentials.json", ".claude.json", "projects"]
        case .custom:
            return []
        }

        func configured(_ key: String) -> URL? {
            guard let path = environment[key], path.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }

        let name = profileFolder
        let config = configured("XDG_CONFIG_HOME") ?? home.appending(path: ".config")
        let standard = home.appending(path: "." + name)
        let roots = [configured(variable), standard, config.appending(path: name)].compactMap { $0 }
        var candidates = roots + children(of: home).filter { $0.lastPathComponent.hasPrefix(".\(name)-") }
        for root in roots {
            candidates += children(of: root.appending(path: "profiles"))
            candidates += children(of: root.appending(path: "accounts"))
        }

        var seen = Set<String>()
        return candidates.compactMap { candidate in
            let folder = candidate.standardizedFileURL.resolvingSymlinksInPath()
            guard seen.insert(folder.path).inserted else { return nil }
            guard markers.contains(where: { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) })
            else { return nil }
            return folder
        }
    }

    private func children(of directory: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().map { directory.appending(path: $0, directoryHint: .isDirectory) }
    }
}
