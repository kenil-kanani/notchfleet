/// When quitting NotchFleet asks first. Quitting stops Peek and the notch cards too, and while
/// NotchFleet's window is open it looks like any other app, so ⌘Q is easy to press when you
/// only meant to put the window away.
public enum QuitConfirmation {
    /// Where a request to quit came from.
    public enum Source: Sendable, Equatable {
        /// **Quit NotchFleet** in the app menu, or ⌘Q.
        case appMenu
        /// **Quit** in the Dock tile's menu.
        case dock
        /// Anything else: the **Quit** button in the General pane, which says what quitting
        /// stops, and macOS logging out or restarting, Sparkle installing an update, Homebrew
        /// and scripts. None of these ask, so they never hang on a dialog.
        case other
    }

    /// What someone picked when asked.
    public enum Choice: Sendable, Equatable {
        case closeWindow
        case quit
        case cancel
    }

    /// Whether to ask before quitting.
    ///
    /// - Parameters:
    ///   - source: Where the request to quit came from.
    ///   - asksBeforeQuitting: The **Ask before quitting** setting.
    public static func shouldAsk(source: Source, asksBeforeQuitting: Bool) -> Bool {
        switch source {
        case .appMenu, .dock: asksBeforeQuitting
        case .other: false
        }
    }

    /// Whether to stop asking. **Don't ask again** counts once someone decides, either way, and
    /// not when they cancel.
    public static func stopsAsking(after choice: Choice, dontAskAgain: Bool) -> Bool {
        dontAskAgain && choice != .cancel
    }
}
