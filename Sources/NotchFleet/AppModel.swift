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
    /// Runs that ended by themselves and haven't been looked at, for the fleet view.
    var reviewList = ReviewList()
    /// Main and subagent threads that are doing something, from the latest thread list. The
    /// fleet view lists them.
    var activeThreads: [ThreadSummary] = []
    /// Whether the pointer is on Peek, so it looks back.
    var isPeekHovered = false
    /// Where Peek sits. `nil` when there's no screen to show it on.
    var layout: NotchLayout?
    var isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// What Peek shows beside the notch, or `nil` when it's hidden.
    var peekStatus: PeekStatus? {
        previewStatus ?? cardStatus
            ?? Peek.status(for: fleet, hovered: isPeekHovered, visibility: preferences.peekVisibility)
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
        static let answersFromNotch = "answersFromNotch"
        static let firstLaunch = "firstLaunch"
        static let hasAnsweredStarAsk = "hasAnsweredStarAsk"
        static let asksBeforeQuitting = "asksBeforeQuitting"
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

    /// Answers T3 Code accepted from the notch, for deciding when to ask for a star.
    var answersFromNotch: Int {
        didSet { defaults.set(answersFromNotch, forKey: Key.answersFromNotch) }
    }

    /// When NotchFleet first ran on this Mac.
    let firstLaunch: Date

    /// Whether someone picked Star on GitHub or Not Now, so the ask never shows again.
    var hasAnsweredStarAsk: Bool {
        didSet { defaults.set(hasAnsweredStarAsk, forKey: Key.hasAnsweredStarAsk) }
    }

    /// Whether ⌘Q and the Dock's Quit ask first, since quitting stops Peek and the cards too.
    var asksBeforeQuitting: Bool {
        didSet { defaults.set(asksBeforeQuitting, forKey: Key.asksBeforeQuitting) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        peekVisibility =
            defaults.string(forKey: Key.peekVisibility).flatMap(PeekVisibility.init(rawValue:)) ?? .whileWorking
        peekAnimates = defaults.object(forKey: Key.peekAnimates) as? Bool ?? true
        hasSeenWelcome = defaults.bool(forKey: Key.hasSeenWelcome)
        answersFromNotch = defaults.integer(forKey: Key.answersFromNotch)
        hasAnsweredStarAsk = defaults.bool(forKey: Key.hasAnsweredStarAsk)
        asksBeforeQuitting = defaults.object(forKey: Key.asksBeforeQuitting) as? Bool ?? true
        if let date = defaults.object(forKey: Key.firstLaunch) as? Date {
            firstLaunch = date
        } else {
            firstLaunch = .now
            defaults.set(firstLaunch, forKey: Key.firstLaunch)
        }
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
