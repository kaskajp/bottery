import Foundation

public struct Claude: Sendable {
    public let directory: URL
    private var settings: URL { directory.appending(path: "settings.json").resolvingSymlinksInPath() }

    public init(directory: URL) { self.directory = directory }

    static func hasProfileState(in folder: URL) -> Bool {
        struct State: Decodable {
            let hasCompletedOnboarding: Bool?
            let oauthAccount: Account?
            struct Account: Decodable {}
        }
        let stateFile = folder.appending(path: ".claude.json")
        var info = stat()
        guard stat(stateFile.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let data = try? Data(contentsOf: stateFile, options: .mappedIfSafe),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return false }
        return state.hasCompletedOnboarding == true || state.oauthAccount != nil
    }

    package func restoreLegacyStatusLine() throws {
        let file = settings
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        guard data.contains(Data("# Bottery status line".utf8)) else { return }
        guard var config = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var line = config["statusLine"] as? [String: Any],
              let command = line["command"] as? String, command.hasPrefix("# Bottery status line\n") else { return }

        let wrapper = #/^# Bottery status line\n'\/(?:[^']|'\\'')+' --capture '\/(?:[^']|'\\'')+'(?: --pipe \| \(\n([\s\S]*)\n\))?$/#
        guard line["type"] as? String == "command", let match = command.wholeMatch(of: wrapper) else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        if let previous = match.1 {
            line["command"] = String(previous)
            config["statusLine"] = line
        } else {
            config.removeValue(forKey: "statusLine")
        }
        let restored = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        guard try Data(contentsOf: file) == data else { throw CocoaError(.fileWriteFileExists) }
        try restored.write(to: file, options: .atomic)
    }
}
