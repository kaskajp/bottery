import Foundation
import Testing
@testable import Quota
@testable import Bottery

private func sample(_ windows: [Window], accountID: String? = nil) throws -> Reading {
    try Reading(windows, updated: Date(timeIntervalSince1970: 1_800_000_000), accountID: accountID)
}

private let work = Account(provider: .claude, name: "Work", path: "~/.claude")
private let personal = Account(provider: .claude, name: "Personal", path: "~/.claude-personal")

@Test func loneReadingHasNoSummaryOrRedundantPin() throws {
    let weekly = try sample([Window(minutes: 10080, used: 36, reset: nil)])
    let pins = MenuBarPins(accounts: [work, personal], readings: [work.id: weekly], saved: "")
    #expect(pins.combined.isEmpty)
    #expect(!pins.canSwitch)
    #expect(pins.selected?.remaining == 64)
}

@Test func separateWindowsHaveNoCombinedSection() throws {
    let session = try sample([Window(minutes: 300, used: 6, reset: nil)])
    let weekly = try sample([Window(minutes: 10080, used: 40, reset: nil)])
    let pins = MenuBarPins(accounts: [work, personal], readings: [work.id: session, personal.id: weekly], saved: "")
    #expect(pins.combined.isEmpty)
    #expect(pins.canSwitch)
    #expect(pins.selected?.remaining == 60)
}

@Test func combinedOnlyAveragesSharedDurationsAndDefaultsToLowestAverage() throws {
    let first = try sample([
        Window(minutes: 300, used: 6, reset: nil),
        Window(minutes: 1440, used: 10, reset: nil),
        Window(minutes: 10080, used: 9, reset: nil)
    ])
    let second = try sample([
        Window(minutes: 1440, used: 30, reset: nil),
        Window(minutes: 10080, used: 95, reset: nil)
    ])
    let pins = MenuBarPins(accounts: [work, personal], readings: [work.id: first, personal.id: second], saved: "")
    #expect(pins.combined.map(\.minutes) == [1440, 10080])
    #expect(pins.combined.map(\.remaining) == [80, 48])
    #expect(pins.selected?.remaining == 48)
}

@Test func duplicateCodexProfilesDoNotCreateAnAverage() throws {
    let weekly = try sample([Window(minutes: 10080, used: 36, reset: nil)], accountID: "A")
    let pins = MenuBarPins(accounts: [work, personal], readings: [work.id: weekly, personal.id: weekly], saved: "")
    #expect(pins.combined.isEmpty)
}

@Test func savedPinTracksOneAccountAndWindowAcrossReorderingAndUsageChanges() throws {
    let tied = try sample([Window(minutes: 300, used: 36, reset: nil), Window(minutes: 10080, used: 36, reset: nil)])
    let accounts = [work, personal]
    let original = MenuBarPins(accounts: accounts, readings: [work.id: tied, personal.id: tied], saved: "")
    let pin = try #require(original.individual[work.id]?.first { $0.minutes == 10080 })
    let updated = try sample([Window(minutes: 300, used: 99, reset: nil), Window(minutes: 10080, used: 9, reset: nil)])
    let readings = [work.id: updated, personal.id: tied]
    let pins = MenuBarPins(accounts: accounts.reversed(), readings: readings, saved: pin.id)
    #expect(pins.selected?.remaining == 91)
    let average = try #require(original.combined.first { $0.minutes == 10080 })
    #expect(MenuBarPins(accounts: accounts, readings: readings, saved: average.id).selected?.remaining == 77.5)
}

@Test func legacyPinsResolveToVisibleRows() throws {
    let both = try sample([Window(minutes: 300, used: 6, reset: nil), Window(minutes: 10080, used: 9, reset: nil)])
    let weekly = try sample([Window(minutes: 10080, used: 95, reset: nil)])
    let readings = [work.id: both, personal.id: weekly]
    let accounts = [work, personal]
    #expect(MenuBarPins(accounts: accounts, readings: readings, saved: work.id.uuidString).selected?.remaining == 91)
    #expect(MenuBarPins(accounts: accounts, readings: readings, saved: "300").selected?.remaining == 94)
    #expect(MenuBarPins(accounts: accounts, readings: readings, saved: "10080").selected?.remaining == 48)
}

@Test func unavailablePinFallsBackOnlyWhileItsReadingIsMissing() throws {
    let weekly = try sample([Window(minutes: 10080, used: 95, reset: nil)])
    let session = try sample([Window(minutes: 300, used: 6, reset: nil)])
    let accounts = [work, personal]
    let readings = [work.id: session, personal.id: weekly]
    let original = MenuBarPins(accounts: accounts, readings: readings, saved: "")
    let pin = try #require(original.individual[work.id]?.first)
    #expect(MenuBarPins(accounts: accounts, readings: [personal.id: weekly], saved: pin.id).selected?.remaining == 5)
    #expect(MenuBarPins(accounts: accounts, readings: [:], saved: pin.id).selected == nil)
    #expect(MenuBarPins(accounts: accounts, readings: readings, saved: pin.id).selected?.remaining == 94)
}
