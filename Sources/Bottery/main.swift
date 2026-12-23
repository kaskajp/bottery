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

// Running Claude Code sessions can retain the old command until they restart.
if CommandLine.arguments.dropFirst().first == "--capture" {
    if CommandLine.arguments.last == "--pipe" {
        FileHandle.standardOutput.write(FileHandle.standardInput.readDataToEndOfFile())
    }
    exit(0)
}

let application = NSApplication.shared
let delegate = BotteryApp()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
