import Foundation

struct PendingUpdate {
    private let defaults: UserDefaults
    private let installedBuild: Int
    private static let key = "pendingUpdateBuild"

    private(set) var build: Int? {
        didSet { defaults.set(build, forKey: Self.key) }
    }

    init(installedBuild: Int, defaults: UserDefaults) {
        self.installedBuild = installedBuild
        self.defaults = defaults
        let saved = defaults.integer(forKey: Self.key)
        if saved > installedBuild {
            build = saved
        } else if saved != 0 {
            defaults.removeObject(forKey: Self.key)
        }
    }

    mutating func record(_ version: String) {
        guard let number = Int(version), number > installedBuild else { return }
        build = number
    }

    mutating func reconcile(with versions: [String]) {
        guard let build, !versions.contains(String(build)) else { return }
        self.build = nil
    }
}

#if DIRECT_DOWNLOAD
import Sparkle
import SwiftUI

@MainActor
final class AppUpdates: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate, SPUUpdaterDelegate {
    static let shared = AppUpdates()

    @Published private var pending = PendingUpdate(
        installedBuild: Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0,
        defaults: .standard
    )
    var available: Bool { pending.build != nil }

    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )

    func start() {
        controller.startUpdater()
    }

    var automatic: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    func check() {
        NSApp.windows.first { $0 is Dropdown }?.orderOut(nil)
        controller.checkForUpdates(nil)
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        pending.record(update.versionString)
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        // Sparkle filters skipped builds out of background checks after this callback.
        pending.reconcile(with: appcast.items.map(\.versionString))
    }
}
#endif
