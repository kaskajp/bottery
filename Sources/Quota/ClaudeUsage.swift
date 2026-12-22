import Foundation

enum ClaudeUsageError: LocalizedError {
    case missing, unavailable, timedOut, noLimits

    var errorDescription: String? {
        switch self {
        case .missing: "Install Claude Code or enable the status line in account options."
        case .unavailable: "Claude Code couldn’t check usage. Check your connection and update Claude Code."
        case .timedOut: "Claude Code took too long to check usage. Try refreshing."
        case .noLimits: "No plan limits reported. Check your sign-in and /usage in this Claude Code profile."
        }
    }
}

extension Claude {
    private static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var paths = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                     "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.bun/bin"]
        let nvm = home + "/.nvm/versions/node"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []
        paths += versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { nvm + "/" + $0 + "/bin" }
        paths += (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        for directory in paths where directory.hasPrefix("/") {
            let path = directory + "/claude"
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    func usageProcess(executable: URL, home: URL, environment: [String: String]) -> Process {
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.arguments = ["--safe-mode", "--no-session-persistence", "--tools", "", "--strict-mcp-config",
                             "--output-format", "json", "-p", "/usage"]
        // A shell's auth overrides must never supply the same identity to every profile.
        var env = environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC_") }
        let standard = home.appending(path: ".claude").resolvingSymlinksInPath()
        if directory.resolvingSymlinksInPath().path != standard.path {
            env["CLAUDE_CONFIG_DIR"] = directory.path
        }
        env["PATH"] = executable.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["LC_ALL"] = "en_US.UTF-8"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    package func usage() async throws -> Reading {
        guard let executable = Self.executable() else { throw ClaudeUsageError.missing }
        guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw ClaudeUsageError.noLimits
        }
        let process = usageProcess(executable: executable, home: FileManager.default.homeDirectoryForCurrentUser,
                                   environment: ProcessInfo.processInfo.environment)
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { throw ClaudeUsageError.unavailable }
        let deadline = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: deadline)
        defer { deadline.cancel() }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do {
                    let data = try output.fileHandleForReading.readToEnd() ?? Data()
                    process.waitUntilExit()
                    continuation.resume(returning: data)
                } catch {
                    if process.isRunning { process.terminate() }
                    continuation.resume(throwing: ClaudeUsageError.unavailable)
                }
            }
        }
        if process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL {
            throw ClaudeUsageError.timedOut
        }
        guard process.terminationStatus == 0 else { throw ClaudeUsageError.unavailable }
        return try Self.parseUsage(data, at: Date())
    }

    static func parseUsage(_ data: Data, at now: Date) throws -> Reading {
        struct Response: Decodable {
            let is_error: Bool
            let local_command: String?
            let result: String
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              !response.is_error, response.local_command == nil || response.local_command == "usage"
        else { throw ClaudeUsageError.unavailable }

        let durations = ["Current session": 300, "Current day": 1440, "Current week": 10080,
                         "Current week (all models)": 10080]
        var windows = [Window]()
        for line in response.result.split(whereSeparator: \.isNewline) {
            guard let match = line.firstMatch(of: /^\s*([^:]+):\s*([0-9]+(?:\.[0-9]+)?)%\s+used\b/),
                  let minutes = durations[String(match.1)], let used = Double(match.2) else { continue }
            let reset = resetTime(in: line, at: now)
            windows.append(try Window(minutes: minutes, used: used, reset: reset?.timeIntervalSince1970))
        }
        guard !windows.isEmpty else { throw ClaudeUsageError.noLimits }
        return try Reading(windows, updated: now).claudeSnapshot(at: now)
    }

    private static func resetTime(in line: Substring, at now: Date) -> Date? {
        guard let match = line.firstMatch(of: /resets\s+([A-Za-z]{3})\s+(\d{1,2})\s+at\s+(\d{1,2})(?::(\d{2}))?\s*([aApP][mM])?\s*\(([^)]+)\)/),
              let zone = TimeZone(identifier: String(match.6)), let day = Int(match.2),
              let hour = Int(match.3) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = zone
        guard let month = calendar.shortMonthSymbols.firstIndex(of: String(match.1)) else { return nil }
        let time = match.5.map { hour % 12 + ($0.lowercased() == "pm" ? 12 : 0) } ?? hour
        let minute = match.4.flatMap { Int($0) } ?? 0
        // Claude omits the year, including for next week's reset over New Year.
        let year = calendar.component(.year, from: now)
        for candidate in (year - 1)...(year + 1) {
            let parts = DateComponents(year: candidate, month: month + 1, day: day, hour: time, minute: minute)
            guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { continue }
            if abs(date.timeIntervalSince(now)) < 8 * 86400 { return date }
        }
        return nil
    }
}
