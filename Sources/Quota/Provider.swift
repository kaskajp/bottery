import Foundation

package enum Provider: String, Codable, CaseIterable, Sendable {
    case codex = "ChatGPT", claude = "Claude"

    private var profileFolder: String {
        switch self {
        case .codex: "codex"
        case .claude: "claude"
        }
    }

    package var location: String { "~/.\(profileFolder)" }

    package func recognizesProfile(at folder: URL) async -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return hasProfileFiles(in: folder, home: home) {
            profileCandidates(home: home, environment: ProcessInfo.processInfo.environment)
                .contains { $0.standardizedFileURL.resolvingSymlinksInPath().path == folder.path }
        }
    }

    private func hasProfileFiles(in folder: URL, home: URL, knownLocation: () -> Bool) -> Bool {
        func file(_ name: String) -> Bool {
            var info = stat()
            return stat(folder.appending(path: name).path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
        }

        // A usage check can create empty sessions and projects directories in an unrelated folder.
        switch self {
        case .codex:
            return file("auth.json") || file("session_index.jsonl") || file(".codex-global-state.json")
                || (file("config.toml") && knownLocation())
        case .claude:
            if file(".credentials.json") || (file("settings.json") && knownLocation()) { return true }
            // The default profile keeps its state in the parent home directory.
            guard folder.path != home.path else { return false }
            let standard = home.appending(path: ".claude").resolvingSymlinksInPath()
            return Claude.hasProfileState(in: folder.path == standard.path ? home : folder)
        }
    }

    package func profiles(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [URL] {
        var seen = Set<String>()
        return profileCandidates(home: home, environment: environment).compactMap { candidate in
            let folder = candidate.standardizedFileURL.resolvingSymlinksInPath()
            var directory: ObjCBool = false
            guard seen.insert(folder.path).inserted,
                  FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory), directory.boolValue,
                  hasProfileFiles(in: folder, home: home, knownLocation: { true }) else { return nil }
            return folder
        }
    }

    private func profileCandidates(home: URL, environment: [String: String]) -> [URL] {
        func configured(_ key: String) -> URL? {
            guard let path = environment[key], path.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }

        let variable = self == .codex ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR"
        let name = profileFolder
        let config = configured("XDG_CONFIG_HOME") ?? home.appending(path: ".config")
        let standard = home.appending(path: "." + name)
        let roots = [configured(variable), standard, config.appending(path: name)].compactMap { $0 }
        var candidates = roots + children(of: home).filter { $0.lastPathComponent.hasPrefix(".\(name)-") }
        for root in roots {
            candidates += children(of: root.appending(path: "profiles"))
            candidates += children(of: root.appending(path: "accounts"))
        }
        return candidates
    }

    private func children(of directory: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().map { directory.appending(path: $0, directoryHint: .isDirectory) }
    }
}
