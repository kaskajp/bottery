import Foundation
import Quota
import SwiftUI

struct Account: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var provider: Provider
    var name: String
    var path: String

    var displayLabel: String? { displayLabel(for: name) }

    func displayLabel(for name: String) -> String? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.caseInsensitiveCompare(provider.rawValue) != .orderedSame else { return nil }
        return label
    }
    var displayName: String {
        guard let displayLabel else { return provider.rawValue }
        return "\(provider.rawValue) · \(displayLabel)"
    }
    var url: URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath()
    }
    var claude: Claude { Claude(directory: url) }

    static func saved(in defaults: UserDefaults = .standard) throws -> [Account]? {
        guard let data = defaults.data(forKey: "accounts") else { return nil }
        return try decodeSaved(data)
    }

    static func decodeSaved(_ data: Data) throws -> [Account] {
        struct Entry: Decodable {
            enum CodingKeys: CodingKey { case provider }
            let account: Account?

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                let provider = try fields.decode(String.self, forKey: .provider)
                account = provider == "JSON file" ? nil : try Account(from: decoder)
            }
        }
        return try JSONDecoder().decode([Entry].self, from: data).compactMap(\.account)
    }

    func liveReading() async throws -> Reading {
        switch provider {
        case .codex: try await Codex.read(home: url).current(at: Date())
        case .claude: try await claude.usage()
        }
    }
}

struct MenuBarPins {
    struct Limit: Identifiable {
        let id: String
        let minutes: Int
        let remaining: Double
        let source: Quota.Window?
        var name: String { Window.name(for: minutes) }
    }

    let combined: [Limit]
    let individual: [UUID: [Limit]]
    let selected: Limit?
    let canSwitch: Bool

    init(accounts: [Account], readings: [UUID: Reading], saved: String) {
        let values = accounts.compactMap { readings[$0.id] }
        let durations = Set(values.flatMap { $0.windows.map(\.minutes) }).sorted()
        let shared = durations.compactMap { minutes -> Limit? in
            guard Reading.contributions(values, minutes: minutes).count > 1,
                  let remaining = Reading.combined(values, minutes: minutes) else { return nil }
            return Limit(id: "combined:\(minutes)", minutes: minutes, remaining: remaining, source: nil)
        }
        var limits = [UUID: [Limit]]()
        for (id, reading) in readings {
            var occurrences = [Int: Int]()
            limits[id] = reading.windows.map { window in
                let occurrence = occurrences[window.minutes, default: 0]
                occurrences[window.minutes] = occurrence + 1
                let key = "\(id.uuidString):\(window.minutes)"
                return Limit(id: occurrence == 0 ? key : "\(key):\(occurrence)",
                             minutes: window.minutes, remaining: window.remaining, source: window)
            }
        }
        combined = shared
        individual = limits
        let rows = accounts.flatMap { limits[$0.id] ?? [] }
        canSwitch = shared.count + rows.count > 1
        let all = shared + rows
        let fallback = (shared.isEmpty ? rows : shared).min { $0.remaining < $1.remaining }
        if let legacyAccount = UUID(uuidString: saved) {
            selected = individual[legacyAccount]?.min { $0.remaining < $1.remaining } ?? fallback
        } else if let legacyDuration = Int(saved) {
            selected = all.first { $0.minutes == legacyDuration } ?? fallback
        } else {
            selected = all.first { $0.id == saved } ?? fallback
        }
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published private(set) var accounts = [Account]()
    @Published private(set) var readings = [UUID: Reading]()
    @Published private(set) var errors = [UUID: String]()
    @Published private(set) var setupError: String?
    @Published var pinned: String {
        didSet { defaults.set(pinned, forKey: "pinned") }
    }
    private let defaults: UserDefaults
    private var lastAttempt = [UUID: Date]()
    private var refreshing = false
    private var pending: (reason: RefreshReason, requestedAt: Date)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        pinned = defaults.string(forKey: "pinned") ?? ""
        guard let saved = try? Account.saved(in: defaults) else { return }
        accounts = saved
        guard !defaults.bool(forKey: "restoredClaudeStatusLines") else { return }
        for account in saved where account.provider == .claude {
            do {
                try account.claude.restoreLegacyStatusLine()
            } catch {
                setupError = "Couldn’t restore the Claude Code status line for \(account.displayName). Check settings.json and restart Bottery."
            }
        }
        if setupError == nil { defaults.set(true, forKey: "restoredClaudeStatusLines") }
    }

    func start() {
        Task { [weak self] in
            if self?.defaults.object(forKey: "accounts") == nil {
                await self?.detectDefaultProfile()
            } else {
                await self?.refresh(.scheduled)
            }
            while !Task.isCancelled, self != nil {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                await self?.refresh(.scheduled)
            }
        }
    }

    private func detectDefaultProfile() async {
        let profile = Account(provider: .codex, name: "Personal", path: Provider.codex.location)
        guard (try? await validateProfile(profile)) != nil, let reading = try? await profile.liveReading(),
              defaults.object(forKey: "accounts") == nil else { return }
        do {
            try connect(profile, reading: reading)
        } catch {
            setupError = error.localizedDescription
        }
    }

    var pins: MenuBarPins { MenuBarPins(accounts: accounts, readings: readings, saved: pinned) }

    var reportingWarning: String? {
        guard !errors.isEmpty else { return nil }
        let missing = accounts.filter { readings[$0.id] == nil }
        guard !missing.isEmpty, missing.allSatisfy({ errors[$0.id] != nil }) else { return nil }
        let names = missing.map(\.displayName).formatted(.list(type: .and))
        if accounts.count == 1 { return "\(names) isn’t reporting." }
        return "\(readings.count) of \(accounts.count) accounts reporting\nNo reading from \(names)."
    }

    func balanceHelp(minutes: Int) -> String {
        let reporting = accounts.compactMap { account in
            readings[account.id].map { (account: account, reading: $0) }
        }
        let included = Reading.contributions(reporting.map(\.reading), minutes: minutes)
        guard !included.isEmpty else { return "No accounts reporting yet." }
        let heading = "Accounts in this average"
        let rows = included.map { index, remaining in
            let account = reporting[index].account
            return "\(account.displayName) — \(percent(remaining))"
        }
        return ([heading] + rows).joined(separator: "\n")
    }

    var title: String {
        guard !accounts.isEmpty else { return "" }
        return percent(pins.selected?.remaining)
    }

    private func persist(_ newAccounts: [Account]) throws {
        defaults.set(try JSONEncoder().encode(newAccounts), forKey: "accounts")
    }

    enum ConnectionError: LocalizedError, Equatable {
        case relativePath, missingFolder, notFolder, inaccessible, duplicate
        case unrecognizedProfile(Provider)

        var errorDescription: String? {
            switch self {
            case .relativePath: "Start the path with ~/ or /."
            case .missingFolder: "This folder doesn’t exist."
            case .notFolder: "This path points to a file. Choose a folder."
            case .inaccessible: "Bottery can’t access this folder."
            case .duplicate: "This profile is already connected."
            case .unrecognizedProfile(.codex): "This doesn’t look like a Codex profile. Try ~/.codex."
            case .unrecognizedProfile(.claude): "This doesn’t look like a Claude Code profile. Try ~/.claude."
            }
        }
    }

    func add(_ account: Account, check: (Account) async throws -> Reading = { try await $0.liveReading() }) async throws {
        try await validateProfile(account)
        let reading = try await check(account)
        try Task.checkCancellation()
        try connect(account, reading: reading)
    }

    private func connect(_ draft: Account, reading: Reading) throws {
        try validateLocation(draft)
        var account = draft
        account.name = draft.displayLabel ?? defaultName(for: draft)
        try persist(accounts + [account])
        accounts.append(account)
        readings[account.id] = reading
        lastAttempt[account.id] = reading.updated
        setupError = nil
    }

    func moveAccounts(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        var updated = accounts
        updated.move(fromOffsets: source, toOffset: destination)
        guard updated != accounts else { return }
        try persist(updated)
        accounts = updated
    }

    func rename(_ id: UUID, to label: String) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        var updated = accounts
        let account = accounts[index]
        updated[index].name = account.displayLabel(for: label) ?? defaultName(for: account)
        guard updated[index].name != accounts[index].name else { return }
        try persist(updated)
        accounts = updated
    }

    private func defaultName(for account: Account) -> String {
        let profiles = accounts.filter { $0.provider == account.provider && $0.id != account.id }
        guard profiles.contains(where: { $0.displayLabel == nil }) else { return account.provider.rawValue }
        let labels = Set(profiles.compactMap { $0.displayLabel?.lowercased() })
        var index = 2
        while labels.contains("account \(index)") { index += 1 }
        return "Account \(index)"
    }

    private func validateProfile(_ account: Account) async throws {
        try validateLocation(account)
        guard await account.provider.recognizesProfile(at: account.url) else {
            throw ConnectionError.unrecognizedProfile(account.provider)
        }
        try Task.checkCancellation()
    }

    private func validateLocation(_ account: Account) throws {
        guard account.path.hasPrefix("/") || account.path.hasPrefix("~/") else { throw ConnectionError.relativePath }
        let path = account.url.path
        var info = stat()
        guard stat(path, &info) == 0 else {
            switch errno {
            case ENOENT: throw ConnectionError.missingFolder
            case ENOTDIR: throw ConnectionError.notFolder
            default: throw ConnectionError.inaccessible
            }
        }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw ConnectionError.notFolder }
        guard access(path, R_OK | X_OK) == 0 else { throw ConnectionError.inaccessible }
        if accounts.contains(where: { $0.url.path == path }) { throw ConnectionError.duplicate }
    }

    func remove(_ account: Account) throws {
        let updated = accounts.filter { $0.id != account.id }
        try persist(updated)
        readings[account.id] = nil
        lastAttempt[account.id] = nil
        errors[account.id] = nil
        accounts = updated
        if pinned == account.id.uuidString || pinned.hasPrefix(account.id.uuidString + ":") { pinned = "" }
        if !updated.isEmpty { Task { await refresh() } }
    }

    enum RefreshReason {
        case immediate, scheduled, dropdownOpened

        func isDue(after elapsed: TimeInterval) -> Bool {
            switch self {
            case .immediate: true
            case .scheduled: elapsed >= 300
            case .dropdownOpened: elapsed > 60
            }
        }
    }

    func refresh(
        _ reason: RefreshReason = .immediate,
        at now: Date = Date(),
        check: @escaping @Sendable (Account) async throws -> Reading = { try await $0.liveReading() }
    ) async {
        if refreshing {
            if reason != .scheduled && pending?.reason != .immediate { pending = (reason, now) }
            return
        }
        refreshing = true
        await withTaskGroup(of: (Account, Result<Reading, Error>).self) { group in
            for account in accounts {
                let previous = readings[account.id]
                let lastCheck = max(previous?.updated ?? .distantPast, lastAttempt[account.id] ?? .distantPast)
                if !reason.isDue(after: now.timeIntervalSince(lastCheck)) {
                    guard let previous else { continue }
                    if (try? previous.current(at: now)) != nil { continue }
                    let reset = previous.windows.contains { ($0.reset ?? .distantFuture) <= now }
                    if account.provider == .claude && !reset {
                        group.addTask { (account, Result { try previous.claudeSnapshot(at: now) }) }
                        continue
                    }
                }
                lastAttempt[account.id] = now
                group.addTask {
                    do {
                        return (account, .success(try await check(account)))
                    } catch {
                        guard account.provider == .claude,
                              let fallback = try? previous?.claudeSnapshot(at: Date(), refreshFailed: true)
                        else { return (account, .failure(error)) }
                        return (account, .success(fallback))
                    }
                }
            }
            for await (account, result) in group {
                guard accounts.contains(where: { $0.id == account.id }) else { continue }
                do {
                    readings[account.id] = try result.get()
                    errors[account.id] = nil
                } catch {
                    readings[account.id] = nil
                    errors[account.id] = error.localizedDescription
                }
            }
        }
        if let legacyAccount = UUID(uuidString: pinned), readings[legacyAccount] != nil,
           let selection = pins.selected {
            pinned = selection.id
        } else if let legacyDuration = Int(pinned), let selection = pins.selected, selection.minutes == legacyDuration {
            pinned = selection.id
        }
        refreshing = false
        if let pending {
            self.pending = nil
            await refresh(pending.reason, at: pending.requestedAt, check: check)
        }
    }
}

func percent(_ amount: Double?) -> String {
    guard let amount else { return "—" }
    if amount > 0 && amount < 1 { return "<1%" }
    return "\(Int(amount.rounded()))%"
}
