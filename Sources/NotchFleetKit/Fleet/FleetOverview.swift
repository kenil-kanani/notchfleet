import Foundation

/// One thread in the fleet view: a main thread that's working, about to start, or waiting
/// on you.
public struct FleetRow: Identifiable, Hashable, Sendable {
    public enum State: Hashable, Sendable {
        /// An agent asked you a question.
        case question
        /// An agent waits on your approval.
        case approval
        /// It waits on something else in T3 Code, like a secret or a sign-in step.
        case waiting
        /// A guest's message waits to be sent.
        case guestRequest
        /// An agent is busy on it.
        case working
        /// A run is getting ready.
        case starting
        /// Its next turn waits behind the current one.
        case queued

        /// Whether it waits on a person.
        public var needsYou: Bool {
            switch self {
            case .question, .approval, .waiting, .guestRequest: true
            case .working, .starting, .queued: false
            }
        }

        /// Whether a run is under way, so how long it has run means something.
        public var hasRunUnderWay: Bool {
            switch self {
            case .starting, .queued: false
            default: true
            }
        }
    }

    public let threadID: String
    /// The thread's title, or "A thread" when it has none yet.
    public let title: String
    public let state: State
    public let projectID: String?
    /// The provider running the thread, like `claudeAgent` or `codex`.
    public let providerInstanceID: String?
    /// The model's ID, like `claude-opus-5-5`.
    public let model: String?
    /// The run under way, for how long it has run. `nil` when no run is under way.
    public let runID: String?

    public var id: String { threadID }

    public init(
        threadID: String, title: String, state: State, projectID: String? = nil, providerInstanceID: String? = nil,
        model: String? = nil, runID: String? = nil
    ) {
        self.threadID = threadID
        self.title = title
        self.state = state
        self.projectID = projectID
        self.providerInstanceID = providerInstanceID
        self.model = model
        self.runID = runID
    }
}

/// Every main thread that's doing something, for the fleet view under the notch.
///
/// Threads that wait on you come first, in the order they asked, so the list reads like the
/// cards would. Then the ones working, then the ones about to. Within those, the newest
/// thread comes first, by when it was made, so rows don't jump around as threads update.
public struct FleetOverview: Hashable, Sendable {
    /// How many rows the view shows. The rest are counted under them.
    public static let visibleLimit = 6

    public let rows: [FleetRow]

    public init(rows: [FleetRow] = []) {
        self.rows = rows
    }

    /// Builds the rows from the active thread list and what waits on you.
    public init(threads: [ThreadSummary], attention: AttentionQueue) {
        let requestOrder = Dictionary(
            attention.items.enumerated().map { ($0.element.threadID, $0.offset) }, uniquingKeysWith: min)
        // A thread's first request in the queue decides what it waits on, as with the cards.
        let firstRequests = Dictionary(
            attention.items.map { ($0.threadID, $0.kind) }, uniquingKeysWith: { first, _ in first })

        let ranked = threads.filter { !$0.isSubagent }.map { thread -> (row: FleetRow, rank: Rank) in
            let state = Self.state(of: thread, request: firstRequests[thread.threadID])
            let title = thread.title.trimmed.isEmpty ? "A thread" : thread.title.trimmed
            let row = FleetRow(
                threadID: thread.threadID, title: title, state: state, projectID: thread.projectID,
                providerInstanceID: thread.providerInstanceID, model: thread.model,
                runID: state.hasRunUnderWay ? thread.latestRunID : nil)
            let rank = Rank(
                group: Self.group(of: state), requestOrder: requestOrder[thread.threadID] ?? .max,
                createdAt: thread.createdAt ?? .distantPast, threadID: thread.threadID)
            return (row, rank)
        }
        rows = ranked.sorted { $0.rank < $1.rank }.map(\.row)
    }

    /// The rows the view shows.
    public var visibleRows: [FleetRow] { Array(rows.prefix(Self.visibleLimit)) }

    /// How many rows didn't fit.
    public var hiddenCount: Int { max(0, rows.count - Self.visibleLimit) }

    /// What's going on, in a few words, like "1 needs you · 2 working".
    public var summary: String {
        let needsYou = rows.count { $0.state.needsYou }
        let working = rows.count { $0.state == .working }
        let starting = rows.count { $0.state == .starting }
        let queued = rows.count { $0.state == .queued }
        var parts: [String] = []
        if needsYou > 0 { parts.append(needsYou == 1 ? "1 needs you" : "\(needsYou) need you") }
        if working > 0 { parts.append("\(working) working") }
        if starting > 0 { parts.append("\(starting) starting") }
        if queued > 0 { parts.append("\(queued) queued") }
        return parts.isEmpty ? "Nothing running" : parts.joined(separator: " · ")
    }

    // MARK: Helpers

    private static func state(of thread: ThreadSummary, request: AttentionItem.Kind?) -> FleetRow.State {
        switch request {
        case .question: return .question
        case .approval: return .approval
        case .wait: return .waiting
        case .guestRequest where !thread.isWaiting: return .guestRequest
        case .guestRequest, nil: break
        }
        // Waiting with nothing in the queue yet: the cards haven't caught up, or it's a
        // secret or sign-in step.
        if thread.isWaiting { return .waiting }
        switch thread.status {
        case .queued: return .queued
        case .preparing, .starting: return .starting
        default: return .working
        }
    }

    private static func group(of state: FleetRow.State) -> Int {
        if state.needsYou { return 0 }
        switch state {
        case .working: return 1
        case .starting: return 2
        default: return 3
        }
    }

    private struct Rank: Comparable {
        var group: Int
        var requestOrder: Int
        var createdAt: Date
        var threadID: String

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            if lhs.group != rhs.group { return lhs.group < rhs.group }
            if lhs.requestOrder != rhs.requestOrder { return lhs.requestOrder < rhs.requestOrder }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.threadID < rhs.threadID
        }
    }
}

extension ThreadPage {
    /// When a run started, if this page lists it.
    public func startedAt(ofRun runID: String) -> Date? {
        recentRuns.first { $0.runID == runID }?.startedAt
    }
}
