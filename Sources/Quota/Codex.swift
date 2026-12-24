import Foundation

public enum Codex {
    private static func executable() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let t3 = home.appending(path: ".t3/tools/codex")
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: t3.path)) ?? []
        let paths = [
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", home.path + "/.local/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex"
        ] + versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map {
            t3.appending(path: "\($0)/bin/codex").path
        } + ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"]
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { throw ReadingError.missingCLI }
        return URL(fileURLWithPath: path)
    }

    public static func read(home: URL) async throws -> Reading {
        let process = Process()
        process.executableURL = try executable()
        process.arguments = ["app-server"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        env["CODEX_HOME"] = home.path
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        process.environment = env
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = Task {
            try await Task.sleep(for: .seconds(20))
            if process.isRunning { process.terminate() }
        }
        defer {
            deadline.cancel()
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }
        func send(_ line: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        let encodedVersion = String(decoding: try JSONEncoder().encode(version), as: UTF8.self)
        try send(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"bottery","version":\#(encodedVersion)}}}"#)
        for try await line in output.fileHandleForReading.bytes.lines {
            guard let json = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let id = json["id"] as? Int else { continue }
            guard let result = json["result"] else { throw ReadingError.login }
            if id == 2 {
                return try Reading.codex(JSONSerialization.data(withJSONObject: result), at: Date())
            }
            if id == 1 {
                try send(#"{"method":"initialized"}"#)
                try send(#"{"method":"account/rateLimits/read","id":2,"params":{}}"#)
            }
        }
        throw ReadingError.timedOut
    }
}
