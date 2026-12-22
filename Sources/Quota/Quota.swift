import Foundation

public struct Window: Codable, Equatable, Sendable {
    public let minutes: Int
    public let remaining: Double
    public let reset: Date?
    public var name: String { Self.name(for: minutes) }

    package func resetCountdown(at now: Date) -> String? {
        guard let reset else { return nil }
        let seconds = reset.timeIntervalSince(now)
        guard seconds > 0 else { return "Resetting…" }
        guard seconds >= 60 else { return "Resets in <1m" }
        let duration = Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2,
                   fractionalPart: .hide(rounded: .down))
        )
        return "Resets in \(duration)"
    }

    public static func name(for minutes: Int) -> String {
        switch minutes {
        case 1440: "Daily"
        case 10080: "Weekly"
        case 0: "Current"
        case let n where n % 60 == 0: "\(n / 60) hours"
        default: "\(minutes) min"
        }
    }

    init(minutes: Int, used: Double, reset: Double?) throws {
        guard minutes >= 0, (0...100).contains(used) else { throw ReadingError.invalid }
        self.minutes = minutes
        remaining = 100 - used
        self.reset = reset.map(Date.init(timeIntervalSince1970:))
    }
}

public enum ReadingError: Error, LocalizedError {
    case invalid, login, timedOut, missingCLI, claudeDisabled, waiting, claudeExpired, stale
    public var errorDescription: String? {
        switch self {
        case .invalid: "No supported limits in this reading."
        case .login: "Check your Codex sign-in and connection."
        case .timedOut: "Codex took too long. Try refreshing."
        case .missingCLI: "Install the Codex CLI and sign in with ChatGPT."
        case .claudeDisabled: "Turn on automatic refresh in Manage accounts."
        case .waiting: "Send a prompt in a new Claude Code session for this profile."
        case .claudeExpired: "Last reading expired. Send a prompt in this Claude Code profile to refresh its limits."
        case .stale: "Reading expired. Waiting for fresh limits."
        }
    }
}

public struct Reading: Sendable {
    private static let maxAge: TimeInterval = 3600
    public let windows: [Window]
    public let updated: Date
    public let accountID: String?
    package private(set) var isLastKnown = false
    public var remaining: Double { windows.map(\.remaining).min()! }

    init(_ windows: [Window], updated: Date, accountID: String? = nil) throws {
        guard !windows.isEmpty else { throw ReadingError.invalid }
        self.windows = windows.sorted { $0.minutes < $1.minutes }
        self.updated = updated
        self.accountID = accountID
    }

    public func current(at now: Date) throws -> Self {
        guard now.timeIntervalSince(updated) < Self.maxAge,
              windows.allSatisfy({ ($0.reset ?? .distantFuture) > now }) else { throw ReadingError.stale }
        return self
    }

    package func claudeSnapshot(at now: Date, refreshFailed: Bool = false) throws -> Self {
        let old = now.timeIntervalSince(updated) >= Self.maxAge
        let active = windows.filter { window in
            guard let reset = window.reset else { return !old }
            return reset > now
        }
        guard !active.isEmpty else { throw ReadingError.claudeExpired }
        var snapshot = try Reading(active, updated: updated, accountID: accountID)
        snapshot.isLastKnown = old || refreshFailed || isLastKnown
        return snapshot
    }

    package static func contributions(_ readings: [Reading], minutes: Int? = nil) -> [(index: Int, remaining: Double)] {
        var seen = Set<String>()
        return readings.enumerated().compactMap { index, reading in
            let windows = reading.windows.filter { minutes == nil || $0.minutes == minutes }
            guard let minimum = windows.map(\.remaining).min() else { return nil }
            if let id = reading.accountID, !seen.insert(id).inserted { return nil }
            return (index, minimum)
        }
    }

    public static func combined(_ readings: [Reading], minutes: Int? = nil) -> Double? {
        let values = contributions(readings, minutes: minutes)
        guard !values.isEmpty else { return nil }
        return values.reduce(0) { $0 + $1.remaining } / Double(values.count)
    }

    public static func codex(_ data: Data, at date: Date) throws -> Reading {
        struct Response: Decodable {
            struct Limits: Decodable {
                struct Entry: Decodable {
                    let windowDurationMins: Int?
                    let usedPercent: Double
                    let resetsAt: Double?
                }
                let primary, secondary: Entry?
            }
            let rateLimits: Limits
            let accountId: String?
            let ordinaryUsageAllowed: Bool?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let limits = response.rateLimits
        var windows = try [limits.primary, limits.secondary].compactMap { $0 }.map {
            try Window(minutes: $0.windowDurationMins ?? 0, used: $0.usedPercent, reset: $0.resetsAt)
        }
        if response.ordinaryUsageAllowed == false, !windows.contains(where: { $0.remaining == 0 }) {
            windows.append(try Window(minutes: 0, used: 100, reset: nil))
        }
        return try Reading(windows, updated: date, accountID: response.accountId)
    }

    public static func claude(_ data: Data, at date: Date) throws -> Reading {
        struct Status: Decodable {
            struct Entry: Decodable {
                let used_percentage: Double
                let resets_at: Double?
            }
            struct Limits: Decodable {
                let five_hour, one_day, seven_day: Entry?
            }
            let rate_limits: Limits
        }
        let status = try JSONDecoder().decode(Status.self, from: data)
        let limits = status.rate_limits
        let pairs = [(300, limits.five_hour), (1440, limits.one_day), (10080, limits.seven_day)]
        let windows = try pairs.compactMap { minutes, entry -> Window? in
            guard let limit = entry else { return nil }
            return try Window(minutes: minutes, used: limit.used_percentage, reset: limit.resets_at)
        }
        return try Reading(windows, updated: date)
    }

    private struct Item: Codable {
        let minutes: Int
        let usedPercent: Double
        let resetsAt: Double?
    }

    public static func file(_ data: Data, at date: Date) throws -> Reading {
        let items = try JSONDecoder().decode([Item].self, from: data)
        return try Reading(items.map {
            try Window(minutes: $0.minutes, used: $0.usedPercent, reset: $0.resetsAt)
        }, updated: date)
    }

    public func export() throws -> Data {
        return try JSONEncoder().encode(windows.map {
            Item(minutes: $0.minutes, usedPercent: 100 - $0.remaining, resetsAt: $0.reset?.timeIntervalSince1970)
        })
    }
}
