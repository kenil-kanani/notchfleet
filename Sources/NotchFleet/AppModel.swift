import Foundation
import NotchFleetKit
import Observation

/// The app's live state. Views and controllers read from it and update when it changes.
@MainActor
@Observable
final class AppModel {
    let preferences: Preferences

    /// What's going on across your agents. Starts signed out until the saved sign-in is checked.
    var fleet = FleetState(connection: .signedOut)
    /// A status to show instead of the real one, picked in the Peek pane or passed with
    /// `--preview`.
    var previewStatus: PeekStatus?
    /// A status that matches the card in the notch, like happy eyes right after an answer.
    var cardStatus: PeekStatus?
    /// Runs that ended by themselves, waiting for their card.
    var endedRuns = EndedRuns()
    /// Where Peek sits. `nil` when there's no screen to show it on.
    var layout: NotchLayout?
    var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// What Peek shows beside the notch, or `nil` when it's hidden.
    var peekStatus: PeekStatus? {
        previewStatus ?? cardStatus
            ?? Peek.status(for: fleet, hovered: false, visibility: preferences.peekVisibility)
    }

    /// How everything is going, in one status. The window's General pane shows it.
    var overallStatus: PeekStatus {
        previewStatus ?? Peek.overallStatus(for: fleet)
    }

    /// Whether Peek blinks and looks around. Reduce Motion is checked by the view.
    var peekAnimates: Bool {
        preferences.peekAnimates && !isLowPowerModeEnabled
    }
}

/// Settings saved in UserDefaults.
@MainActor
@Observable
final class Preferences {
    private enum Key {
        static let peekVisibility = "peekVisibility"
        static let peekAnimates = "peekAnimates"
        static let hasSeenWelcome = "hasSeenWelcome"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var peekVisibility: PeekVisibility {
        didSet { defaults.set(peekVisibility.rawValue, forKey: Key.peekVisibility) }
    }

    var peekAnimates: Bool {
        didSet { defaults.set(peekAnimates, forKey: Key.peekAnimates) }
    }

    /// Whether someone got past the welcome page, so connecting again skips it.
    var hasSeenWelcome: Bool {
        didSet { defaults.set(hasSeenWelcome, forKey: Key.hasSeenWelcome) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        peekVisibility =
            defaults.string(forKey: Key.peekVisibility).flatMap(PeekVisibility.init(rawValue:)) ?? .whileWorking
        peekAnimates = defaults.object(forKey: Key.peekAnimates) as? Bool ?? true
        hasSeenWelcome = defaults.bool(forKey: Key.hasSeenWelcome)
    }
}

/// Calls `apply` now and again every time something it reads from an observable object changes.
@MainActor
func trackChanges(_ apply: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking {
        apply()
    } onChange: {
        Task { @MainActor in trackChanges(apply) }
    }
}
