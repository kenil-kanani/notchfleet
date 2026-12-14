/// What Peek is telling you. Each status has its own eyes, so you can read it at a glance.
public enum PeekStatus: String, CaseIterable, Sendable {
    /// Nothing is running and nothing needs you.
    case idle
    /// Agents are working.
    case working
    /// The pointer is over Peek.
    case hovered
    /// An agent asked a question you can answer from the notch.
    case question
    /// An agent needs an approval, which you give in T3 Code.
    case approval
    /// A guest's message is waiting for you to send it.
    case guestRequest
    /// Runs finished.
    case done
    /// A run failed.
    case failed
    /// Agents hit a rate limit.
    case limited
    /// The T3 Code sign-in ends soon.
    case signInEnding
    /// Signed out of T3 Code.
    case signedOut
    /// T3 Code can't be reached.
    case offline
    /// T3 Code isn't running.
    case t3CodeNotRunning

    /// A short name, used in menus.
    public var title: String {
        switch self {
        case .idle: "Idle"
        case .working: "Working"
        case .hovered: "Hovered"
        case .question: "Question"
        case .approval: "Approval"
        case .guestRequest: "Guest request"
        case .done: "Done"
        case .failed: "Failed"
        case .limited: "Rate limited"
        case .signInEnding: "Sign-in ending"
        case .signedOut: "Signed out"
        case .offline: "Offline"
        case .t3CodeNotRunning: "T3 Code not running"
        }
    }

    /// One sentence that says what's going on, used in NotchFleet's window and for accessibility.
    public var summary: String {
        switch self {
        case .idle: "Nothing needs you"
        case .working, .hovered: "Agents are working"
        case .question: "An agent has a question"
        case .approval: "An agent needs your approval"
        case .guestRequest: "A guest message is waiting"
        case .done: "Runs finished"
        case .failed: "A run failed"
        case .limited: "Agents are rate limited"
        case .signInEnding: "Your T3 Code sign-in ends soon"
        case .signedOut: "Signed out of T3 Code"
        case .offline: "Can't reach T3 Code"
        case .t3CodeNotRunning: "T3 Code isn't running"
        }
    }

    /// How Peek's eyes look for this status.
    public var appearance: PeekAppearance {
        switch self {
        case .idle:
            PeekAppearance(shape: .open, tint: .eyeWhite)
        case .working:
            PeekAppearance(shape: .open, tint: .eyeWhite, drifts: true)
        case .hovered:
            PeekAppearance(shape: .look, tint: .eyeWhite)
        case .question:
            PeekAppearance(shape: .wide, tint: PeekColor(hex: 0xC7D2FE), glow: PeekColor(hex: 0xA5B4FC))
        case .approval:
            PeekAppearance(shape: .round, tint: PeekColor(hex: 0xFDE68A), glow: PeekColor(hex: 0xFBBF24))
        case .guestRequest:
            PeekAppearance(shape: .glance, tint: PeekColor(hex: 0xF5D0FE), glow: PeekColor(hex: 0xF0ABFC))
        case .done:
            PeekAppearance(shape: .happy, tint: PeekColor(hex: 0x6EE7B7), glow: PeekColor(hex: 0x34D399))
        case .failed:
            PeekAppearance(shape: .wince, tint: PeekColor(hex: 0xFCA5A5), glow: PeekColor(hex: 0xF87171))
        case .limited, .signInEnding:
            PeekAppearance(shape: .tired, tint: PeekColor(hex: 0xFCD34D), glow: PeekColor(hex: 0xFBBF24))
        case .signedOut:
            PeekAppearance(shape: .closed, tint: PeekColor(hex: 0xFCA5A5))
        case .offline, .t3CodeNotRunning:
            PeekAppearance(shape: .closed, tint: PeekColor(hex: 0x8A8A8A))
        }
    }
}

/// The look of Peek's eyes: their shape, color, glow and motion.
public struct PeekAppearance: Hashable, Sendable {
    public var shape: EyeShape
    public var tint: PeekColor
    /// A soft glow around the eyes, for statuses that need you.
    public var glow: PeekColor?
    /// Whether the eyes slowly look left and right. Only while agents work.
    public var drifts: Bool

    public init(shape: EyeShape, tint: PeekColor, glow: PeekColor? = nil, drifts: Bool = false) {
        self.shape = shape
        self.tint = tint
        self.glow = glow
        self.drifts = drifts
    }

    /// Whether the eyes blink now and then. Eyes that are already shut or squinting don't.
    public var blinks: Bool {
        switch shape {
        case .open, .look, .wide, .round, .glance: true
        case .happy, .wince, .tired, .closed: false
        }
    }
}

extension PeekColor {
    static let eyeWhite = PeekColor(hex: 0xFFFFFF)
}
