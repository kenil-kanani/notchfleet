import AppKit
import Observation
import Sparkle

/// App updates through Sparkle. Releases are signed with an EdDSA key, and the feed and the
/// disk images live on GitHub Releases.
///
/// Builds without a feed URL in Info.plist, like `make app` and debug builds, have no updater.
/// Only `make release` adds the feed, so a development build never offers to replace itself.
///
/// Sparkle asks people before it checks by itself, and only GitHub is contacted when it does.
/// NotchFleet is a menu bar app, so a scheduled update never steals focus: the status menu
/// shows "Install Update…" instead, and the update window opens when it's picked.
@MainActor
@Observable
final class Updater: NSObject {
    /// The version waiting in the status menu, after a scheduled check found it.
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

    /// Lets Sparkle show the update right away only when NotchFleet already has focus.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            if !handleShowingUpdate, !state.userInitiated { pendingVersion = version }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { pendingVersion = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingVersion = nil }
    }
}
