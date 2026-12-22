import SwiftUI
import Quota

if CommandLine.arguments.dropFirst().first == "--check" {
    let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
    do {
        let reading = try await Codex.read(home: home).current(at: Date())
        for window in reading.windows { print(window.name, window.remaining) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
}

if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--capture" {
    umask(0o077)
    let source = Claude(directory: URL(fileURLWithPath: CommandLine.arguments[2]))
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if CommandLine.arguments.last == "--pipe" { FileHandle.standardOutput.write(data) }
    do {
        let configDirectory = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        guard let profile = source.activeProfile(configDirectory: configDirectory),
              try Account.saved()?.contains(where: { $0.url.path == profile.directory.path && $0.capturingClaude }) == true
        else { exit(0) }
        try profile.capture(data, at: Date())
    } catch {
        FileHandle.standardError.write(Data("Bottery could not update Claude limits.\n".utf8))
    }
    exit(0)
}

let application = NSApplication.shared
let delegate = BotteryApp()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
