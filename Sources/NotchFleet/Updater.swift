import AppKit
import Observation
import Sparkle

/// App updates through Sparkle. Releases are signed with an EdDSA key, and the feed and the
/// disk images live on GitHub Releases.
///
/// Builds without a feed URL in Info.plist, like `make app` and debug builds, have no updater.
/// Only `make release` adds the feed, so a development build never offers to replace itself.
///
/// Checks start on, once a day, and only GitHub is contacted. Turning them off in the General
/// pane is saved in the app's preferences and wins over that default.
/// NotchFleet has no menu bar icon and stays out of the Dock with its window closed, so
/// Sparkle shows a scheduled update the way it does for background apps: its update window
/// opens behind your other windows, or in front right after NotchFleet starts. Until you deal
/// with it, the window's General pane offers it too.
@MainActor
@Observable
final class Updater: NSObject {
    /// The version a scheduled check found, until you look at it or the update session ends.
    private(set) var pendingVersion: String?

    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    override init() {
        super.init()
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        automaticallyChecks = controller?.updater.automaticallyChecksForUpdates ?? false
        automaticallyDownloads = controller?.updater.automaticallyDownloadsUpdates ?? false
    }

    /// Whether this build can update itself.
    var isAvailable: Bool { controller != nil }

    var automaticallyChecks = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    var automaticallyDownloads = false {
        didSet { controller?.updater.automaticallyDownloadsUpdates = automaticallyDownloads }
    }

    /// Checks now and shows the result, or shows the update a scheduled check already found.
    func checkForUpdates() {
        guard let controller else { return }
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Sparkle always shows the update window itself. There's no menu to put a reminder in.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        true
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            if !state.userInitiated { pendingVersion = version }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { pendingVersion = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingVersion = nil }
    }
}
