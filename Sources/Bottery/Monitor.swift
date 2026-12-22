import Foundation
import Quota
import SwiftUI

extension Provider {
    var instructions: String {
        switch self {
        case .codex: "Choose a Codex home signed in with ChatGPT. Use a separate CODEX_HOME folder for each account."
        case .claude: "Choose a signed-in Claude Code folder for each account. Bottery checks your limits every five minutes."
        case .custom: "Choose a local JSON file updated hourly or more often. Each limit needs minutes, usedPercent and an optional Unix resetsAt time."
        }
    }
}

struct Account: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var provider: Provider
    var name: String
    var path: String
    var claudeEnabled: Bool?
    var claudeAutoRefresh: Bool?
    var fileBookmark: Data?
    var url: URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath()
    }
    var claude: Claude { Claude(directory: url) }
    var capturingClaude: Bool { provider == .claude && claudeEnabled != false && claude.connected }
    var pollsClaude: Bool { provider == .claude && claudeAutoRefresh == true }
    var hasValidLocation: Bool {
        if provider == .custom, fileBookmark != nil { return true }
        guard path.hasPrefix("/") || path.hasPrefix("~/") else { return false }
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
            && directory.boolValue == (provider != .custom)
    }

    static func saved() throws -> [Account]? {
        guard let data = UserDefaults.standard.data(forKey: "accounts") else { return nil }
        return try JSONDecoder().decode([Account].self, from: data)
    }

    func sharesClaudeCapture(in accounts: [Account]) -> Bool {
        accounts.contains { $0.id != id && $0.capturingClaude && claude.sharesSettings(with: $0.claude) }
    }

    mutating func read(previous: Reading?, poll: Bool) async throws -> Reading {
        if provider == .codex { return try await Codex.read(home: url).current(at: Date()) }
        if provider == .custom { return try readUsageFile().current(at: Date()) }
        if !pollsClaude { return try statusLineReading().claudeSnapshot(at: Date()) }

        if poll {
            do { return try await claude.usage() }
            catch {
                guard let fallback = try? cachedClaude(previous)?.claudeSnapshot(at: Date(), refreshFailed: true) else { throw error }
                return fallback
            }
        }
        guard let latest = cachedClaude(previous) else { throw ReadingError.waiting }
        return try latest.claudeSnapshot(at: Date())
    }

    private mutating func readUsageFile() throws -> Reading {
        #if BOTTERY_SANDBOX
        guard let fileBookmark else { throw UsageFile.AccessError.chooseAgain }
        let file = try UsageFile(bookmark: fileBookmark)
        path = file.path
        self.fileBookmark = file.bookmark
        return file.reading
        #else
        return try UsageFile.read(url)
        #endif
    }

    private func cachedClaude(_ previous: Reading?) -> Reading? {
        guard let feed = try? statusLineReading() else { return previous }
        if let previous, previous.updated >= feed.updated { return previous }
        return feed
    }

    private func statusLineReading() throws -> Reading {
        guard capturingClaude else { throw ReadingError.claudeDisabled }
        guard FileManager.default.fileExists(atPath: claude.feed.path) else { throw ReadingError.waiting }
        return try UsageFile.read(claude.feed)
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published private(set) var accounts: [Account]
    @Published private(set) var readings = [UUID: Reading]()
    @Published private(set) var errors = [UUID: String]()
    @Published private(set) var refreshing = false
    @Published var pinned: String {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    private var lastPoll = Date.distantPast
    private var pending = false

    init() {
        let defaults = UserDefaults.standard
        pinned = defaults.string(forKey: "pinned") ?? ""
        if var saved = try? Account.saved() {
            // Snapshot legacy profiles before enabling one can change the shared status line for all of them.
            for index in saved.indices where saved[index].provider == .claude {
                if saved[index].claudeEnabled == nil { saved[index].claudeEnabled = saved[index].claude.connected }
                if saved[index].claudeAutoRefresh == nil { saved[index].claudeAutoRefresh = saved[index].claudeEnabled }
            }
            accounts = saved
        } else {
            accounts = [.init(provider: .codex, name: "Personal", path: Provider.codex.location)]
        }
        Task { [weak self] in
            while !Task.isCancelled, self != nil {
                await self?.refresh(force: false)
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }

    var durations: [Int] {
        Set(readings.values.flatMap { $0.windows.map(\.minutes) }).sorted()
    }

    func balanceLabel(minutes: Int? = nil) -> String {
        percent(Reading.combined(accounts.compactMap { readings[$0.id] }, minutes: minutes))
    }

    func balanceHelp(minutes: Int? = nil) -> String {
        let reporting = accounts.compactMap { account in
            readings[account.id].map { (account: account, reading: $0) }
        }
        let included = Reading.contributions(reporting.map(\.reading), minutes: minutes)
        guard !included.isEmpty else { return "No accounts reporting yet." }
        let heading = minutes == nil ? "Average of each account’s lowest remaining limit" : "Accounts in this average"
        let rows = included.map { index, remaining in
            let account = reporting[index].account
            return "\(account.provider.rawValue) · \(account.name) — \(percent(remaining))"
        }
        return ([heading] + rows).joined(separator: "\n")
    }

    var pinnedAccount: Account? { accounts.first { $0.id.uuidString == pinned } }
    var title: String {
        if let duration = Int(pinned) {
            return Window.name(for: duration) + " " + balanceLabel(minutes: duration)
        }
        if let account = pinnedAccount {
            let multiple = accounts.filter { $0.provider == account.provider }.count > 1
            let label = multiple || account.provider == .custom ? String(account.name.prefix(12)) : account.provider.rawValue
            return label + " " + percent(readings[account.id]?.remaining)
        }
        let partial = readings.count < accounts.count && !readings.isEmpty
        return balanceLabel() + (partial ? "*" : "")
    }

    private func persist(_ newAccounts: [Account]) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(newAccounts), forKey: "accounts")
    }

    func save(_ newAccounts: [Account]) throws {
        try persist(newAccounts)
        let unchanged = Set(newAccounts.filter { accounts.contains($0) }.map(\.id))
        readings = readings.filter { unchanged.contains($0.key) }
        errors = errors.filter { unchanged.contains($0.key) }
        accounts = newAccounts
        if pinnedAccount == nil && Int(pinned) == nil { pinned = "" }
        Task { await refresh() }
    }

    func toggleAutoRefresh(_ account: Account) throws {
        guard let index = accounts.firstIndex(of: account) else { return }
        var updated = accounts
        updated[index].claudeAutoRefresh = !account.pollsClaude
        try save(updated)
    }

    func toggleClaude(_ account: Account, executable: URL) throws {
        guard let index = accounts.firstIndex(of: account) else { return }
        var updated = accounts
        let enable = !account.capturingClaude
        if enable {
            try account.claude.connect(executable: executable)
        } else if !account.sharesClaudeCapture(in: accounts) {
            try account.claude.disconnect()
        }
        updated[index].claudeEnabled = enable
        try save(updated)
    }

    func refresh(force: Bool = true) async {
        if refreshing {
            pending = pending || force
            return
        }
        refreshing = true
        let now = Date()
        let poll = force || now.timeIntervalSince(lastPoll) >= 300
        if poll { lastPoll = now }
        await withTaskGroup(of: (source: Account, updated: Account, result: Result<Reading, Error>).self) { group in
            for account in accounts {
                let previous = readings[account.id]
                if account.provider == .codex, !poll {
                    guard let previous, (try? previous.current(at: now)) == nil else { continue }
                }
                let reset = previous?.windows.contains { ($0.reset ?? .distantFuture) <= now } == true
                group.addTask {
                    var updated = account
                    do {
                        let reading = try await updated.read(previous: previous, poll: poll || reset)
                        return (account, updated, .success(reading))
                    } catch { return (account, updated, .failure(error)) }
                }
            }
            for await (account, updated, result) in group {
                guard let index = accounts.firstIndex(of: account) else { continue }
                do {
                    if updated != account {
                        var saved = accounts
                        saved[index] = updated
                        try persist(saved)
                        accounts = saved
                    }
                    readings[account.id] = try result.get()
                    errors[account.id] = nil
                } catch {
                    if account.pollsClaude, error as? ReadingError == .waiting, errors[account.id] != nil { continue }
                    readings[account.id] = nil
                    errors[account.id] = error.localizedDescription
                }
            }
        }
        refreshing = false
        if pending {
            pending = false
            await refresh()
        }
    }
}

func percent(_ amount: Double?) -> String {
    guard let amount else { return "—" }
    if amount > 0 && amount < 1 { return "<1%" }
    return "\(Int(amount.rounded()))%"
}
