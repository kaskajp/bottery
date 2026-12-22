import Foundation

public struct Claude: Sendable {
    public let directory: URL
    public var feed: URL { directory.appending(path: "bottery-limits.json") }
    private var settings: URL { directory.appending(path: "settings.json").resolvingSymlinksInPath() }

    public init(directory: URL) { self.directory = directory }

    package func sharesSettings(with other: Claude) -> Bool {
        settings.path == other.settings.path
    }

    package func activeProfile(
        configDirectory: String?, home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Claude? {
        let folder: URL
        if let configDirectory, !configDirectory.isEmpty {
            guard configDirectory.hasPrefix("/") else { return nil }
            folder = URL(fileURLWithPath: configDirectory, isDirectory: true)
        } else {
            folder = home.appending(path: ".claude")
        }
        let active = Claude(directory: folder.standardizedFileURL.resolvingSymlinksInPath())
        return sharesSettings(with: active) ? active : nil
    }

    public func capture(_ data: Data, at date: Date) throws {
        let limits = try Reading.claude(data, at: date).export()
        try limits.write(to: feed, options: .atomic)
    }

    private func configuration() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settings.path) else { return [:] }
        let data = try Data(contentsOf: settings)
        guard let config = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return config
    }

    private func quote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static let marker = "# Bottery status line\n"
    public var connected: Bool {
        guard let line = try? configuration()["statusLine"] as? [String: Any],
              let command = line["command"] as? String else { return false }
        return command.hasPrefix(Self.marker)
    }

    public func connect(executable: URL) throws {
        var config = try configuration()
        var line = config["statusLine"] as? [String: Any] ?? [:]
        let previous = line["command"] as? String
        guard config["statusLine"] == nil || (line["type"] as? String == "command" && previous != nil)
        else { throw CocoaError(.propertyListReadCorrupt) }
        guard previous?.hasPrefix(Self.marker) != true else { return }
        let capture = Self.marker + quote(executable.path) + " --capture " + quote(directory.path)
        line["type"] = "command"
        line["command"] = capture + (previous.map { " --pipe | (\n" + $0 + "\n)" } ?? "")
        config["statusLine"] = line
        try save(config)
    }

    public func disconnect() throws {
        var config = try configuration()
        guard var line = config["statusLine"] as? [String: Any],
              let command = line["command"] as? String, command.hasPrefix(Self.marker) else { return }
        if let divider = command.range(of: " --pipe | (\n"), command.hasSuffix("\n)") {
            line["command"] = String(command[divider.upperBound...].dropLast(2))
            config["statusLine"] = line
        } else if let divider = command.range(of: " --capture '", options: .backwards), command.hasSuffix("'") {
            let path = String(command[divider.upperBound...].dropLast()).replacingOccurrences(of: "'\\''", with: "'")
            guard path.hasPrefix("/"), command.hasSuffix(quote(path)),
                  sharesSettings(with: Claude(directory: URL(fileURLWithPath: path))) else {
                throw CocoaError(.propertyListReadCorrupt)
            }
            config.removeValue(forKey: "statusLine")
        } else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        try save(config)
    }

    private func save(_ config: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settings, options: .atomic)
    }
}
