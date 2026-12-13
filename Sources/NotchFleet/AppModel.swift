import Foundation
import NotchFleetKit
import Observation

/// The app's live state. Views and controllers read from it and update when it changes.
@MainActor
@Observable
final class AppModel {
    let preferences: Preferences

    /// What's going on across your agents. Filled in once the T3 Code connection lands.
    var fleet = FleetState()
    /// A status to show instead of the real one, picked from the Preview Peek menu or
    /// passed with `--preview`.
    var previewStatus: PeekStatus?
    /// Where Peek sits. `nil` when there's no screen to show it on.
    var layout: NotchLayout?
    var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// What Peek shows beside the notch, or `nil` when it's hidden.
    var peekStatus: PeekStatus? {
        previewStatus ?? Peek.status(for: fleet, hovered: false, visibility: preferences.peekVisibility)
    }

    /// What the menu bar icon shows.
    var menuBarStatus: PeekStatus {
        previewStatus ?? Peek.menuBarStatus(for: fleet)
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
    }

    @ObservationIgnored private let defaults: UserDefaults

    var peekVisibility: PeekVisibility {
        didSet { defaults.set(peekVisibility.rawValue, forKey: Key.peekVisibility) }
    }

    var peekAnimates: Bool {
        didSet { defaults.set(peekAnimates, forKey: Key.peekAnimates) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        peekVisibility =
            defaults.string(forKey: Key.peekVisibility).flatMap(PeekVisibility.init(rawValue:)) ?? .whileWorking
        peekAnimates = defaults.object(forKey: Key.peekAnimates) as? Bool ?? true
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
