/// What's going on across your T3 Code agents, as far as Peek cares.
public struct FleetState: Hashable, Sendable {
    public enum Connection: Hashable, Sendable {
        case connected
        case signInEnding
        case limited
        case signedOut
        case offline
        case t3CodeNotRunning
    }

    public enum RunResult: Hashable, Sendable {
        case finished
        case failed
    }

    public var connection: Connection
    public var attention: AttentionQueue
    /// How many threads are running right now.
    public var runningThreads: Int
    /// The latest result you haven't looked at yet.
    public var unseenResult: RunResult?
    /// Whether you're sharing your screen or presenting. Peek hides so it doesn't show up.
    public var isPresenting: Bool

    public init(
        connection: Connection = .connected,
        attention: AttentionQueue = AttentionQueue(),
        runningThreads: Int = 0,
        unseenResult: RunResult? = nil,
        isPresenting: Bool = false
    ) {
        self.connection = connection
        self.attention = attention
        self.runningThreads = runningThreads
        self.unseenResult = unseenResult
        self.isPresenting = isPresenting
    }
}

/// When Peek shows beside the notch.
public enum PeekVisibility: String, CaseIterable, Sendable {
    case always
    case whileWorking
    case whenNeeded

    public var title: String {
        switch self {
        case .always: "Always"
        case .whileWorking: "While agents work"
        case .whenNeeded: "Only when needed"
        }
    }

    public var detail: String {
        switch self {
        case .always: "Peek stays beside the notch, even when nothing is running"
        case .whileWorking: "Peek shows while agents work and when something needs you"
        case .whenNeeded: "The notch looks like the hardware until something needs you"
        }
    }
}

/// Decides what Peek shows.
public enum Peek {
    /// How everything is going, in one status that always says something.
    ///
    /// Losing the connection comes first, because nothing else is accurate without it. Then
    /// requests waiting on you, then failures, then warnings, then finished runs.
    public static func overallStatus(for fleet: FleetState) -> PeekStatus {
        switch fleet.connection {
        case .signedOut: return .signedOut
        case .offline: return .offline
        case .t3CodeNotRunning: return .t3CodeNotRunning
        case .connected, .signInEnding, .limited: break
        }
        if let request = fleet.attention.current { return request.kind.peekStatus }
        if fleet.unseenResult == .failed { return .failed }
        if fleet.connection == .signInEnding { return .signInEnding }
        if fleet.connection == .limited { return .limited }
        if fleet.unseenResult == .finished { return .done }
        return fleet.runningThreads > 0 ? .working : .idle
    }

    /// The status for Peek beside the notch, or `nil` when Peek should be hidden.
    ///
    /// Anything that needs you always shows. Working and idle follow the visibility setting.
    public static func status(
        for fleet: FleetState,
        hovered: Bool,
        visibility: PeekVisibility
    ) -> PeekStatus? {
        if fleet.isPresenting { return nil }
        switch overallStatus(for: fleet) {
        case .idle:
            guard visibility == .always else { return nil }
            return hovered ? .hovered : .idle
        case .working, .hovered:
            guard visibility != .whenNeeded else { return nil }
            return hovered ? .hovered : .working
        case let status:
            return status
        }
    }
}

/// Options you can pass when launching the app, mostly for development.
public enum LaunchOptions {
    /// Reads `--preview <status>`, which shows one of Peek's looks without T3 Code.
    /// For example: `open NotchFleet.app --args --preview question`.
    public static func previewStatus(in arguments: [String]) -> PeekStatus? {
        guard let flag = arguments.firstIndex(of: "--preview"), arguments.indices.contains(flag + 1) else {
            return nil
        }
        return PeekStatus(rawValue: arguments[flag + 1])
    }
}
