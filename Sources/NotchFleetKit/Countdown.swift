import Foundation

/// Time left before a card leaves on its own. It stops while the pointer is on the card,
/// so you can finish reading, and picks up where it left off.
public struct Countdown: Equatable, Sendable {
    public let total: TimeInterval
    /// What was left when it last stopped or started.
    private var left: TimeInterval
    /// Since when it's been counting. Nil while it's stopped.
    private var runningSince: Date?

    public init(total: TimeInterval, startingAt now: Date) {
        self.total = total
        left = total
        runningSince = now
    }

    public var isRunning: Bool { runningSince != nil }

    public func remaining(at now: Date) -> TimeInterval {
        guard let runningSince else { return left }
        return max(0, left - now.timeIntervalSince(runningSince))
    }

    /// How much is left, from 1 down to 0.
    public func fraction(at now: Date) -> Double {
        total > 0 ? remaining(at: now) / total : 0
    }

    public mutating func pause(at now: Date) {
        left = remaining(at: now)
        runningSince = nil
    }

    public mutating func resume(at now: Date) {
        guard runningSince == nil else { return }
        runningSince = now
    }
}
