import Foundation

/// When NotchFleet's window asks for a star on GitHub. It asks once, only after NotchFleet has
/// been useful, and only in its own window: never in the notch, which is for your agents.
public enum StarAsk {
    /// Answers sent from the notch before asking.
    public static let answersBeforeAsking = 5
    /// How long after the first launch to ask anyway, for people who mostly watch Peek.
    public static let daysBeforeAsking = 7

    public static let repository = URL(string: "https://github.com/kenil-kanani/notchfleet")!

    /// Whether to show the ask.
    ///
    /// - Parameters:
    ///   - answersFromNotch: Answers T3 Code accepted from the notch.
    ///   - firstLaunch: When NotchFleet first ran on this Mac.
    ///   - isSignedIn: Whether NotchFleet is signed in to T3 Code, so it's had a chance to help.
    ///   - wasAnswered: Whether someone already picked Star on GitHub or Not Now.
    public static func isDue(
        answersFromNotch: Int,
        firstLaunch: Date,
        isSignedIn: Bool,
        wasAnswered: Bool,
        now: Date = .now
    ) -> Bool {
        guard !wasAnswered else { return false }
        if answersFromNotch >= answersBeforeAsking { return true }
        let waited = now.timeIntervalSince(firstLaunch) >= Double(daysBeforeAsking) * 24 * 60 * 60
        return isSignedIn && waited
    }
}
