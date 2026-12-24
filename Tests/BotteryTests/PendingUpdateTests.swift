import Foundation
import Testing
@testable import Bottery

@Test func pendingUpdateSurvivesRelaunchAndBackgroundFiltering() {
    let suite = "BotteryTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    var pending = PendingUpdate(installedBuild: 5, defaults: defaults)
    pending.record("6")
    var reopened = PendingUpdate(installedBuild: 5, defaults: defaults)
    reopened.reconcile(with: ["6"])
    #expect(reopened.build == 6)
    #expect(PendingUpdate(installedBuild: 6, defaults: defaults).build == nil)
}

@Test func withdrawnUpdateClearsWithoutAdvertisingUnverifiedReplacement() {
    let suite = "BotteryTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    var pending = PendingUpdate(installedBuild: 5, defaults: defaults)
    pending.record("6")
    pending.reconcile(with: ["7", "5"])
    #expect(pending.build == nil)
    #expect(PendingUpdate(installedBuild: 5, defaults: defaults).build == nil)
    pending.record("7")
    #expect(pending.build == 7)
}
