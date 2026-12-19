import Foundation

/// A main thread's run that ended by itself, finished or failed, waiting for its card.
public struct EndedRun: Hashable, Sendable {
    public let threadID: String
    /// T3 Code's run, for reading what it ended with.
    public let runID: String?
    public let result: FleetState.RunResult
    public let endedAt: Date
    /// The thread as the list last showed it. A finished thread drops off the list of active
    /// ones, so its card can't count on finding it there.
    public let thread: ThreadSummary?

    public init(
        threadID: String, runID: String?, result: FleetState.RunResult, endedAt: Date, thread: ThreadSummary? = nil
    ) {
        self.threadID = threadID
        self.runID = runID
        self.result = result
        self.endedAt = endedAt
        self.thread = thread
    }
}

/// Runs whose cards haven't shown yet, oldest first.
///
/// Requests come first, so results can pile up while you answer one. Only each thread's
/// latest run is kept, at most `limit` of them, and a result that waited longer than
/// `freshFor` is dropped, since it's no longer news.
public struct EndedRuns: Hashable, Sendable {
    public static let limit = 3
    public static let freshFor: TimeInterval = 5 * 60

    public private(set) var runs: [EndedRun] = []

    public init() {}

    public var isEmpty: Bool { runs.isEmpty }

    public mutating func add(_ run: EndedRun) {
        runs.removeAll { $0.threadID == run.threadID }
        runs.append(run)
        if runs.count > Self.limit { runs.removeFirst(runs.count - Self.limit) }
    }

    /// Whether a thread's run waits for its card.
    public func contains(threadID: String) -> Bool {
        runs.contains { $0.threadID == threadID }
    }

    /// Drops a thread's run, for one you've already looked at.
    public mutating func remove(threadID: String) {
        runs.removeAll { $0.threadID == threadID }
    }

    /// Takes the oldest run that's still news, and drops the ones that aren't.
    public mutating func next(at now: Date) -> EndedRun? {
        runs.removeAll { now.timeIntervalSince($0.endedAt) > Self.freshFor }
        return runs.isEmpty ? nil : runs.removeFirst()
    }
}

/// What a run ended with, for its card.
public struct RunDetail: Equatable, Sendable {
    public struct Failure: Equatable, Sendable {
        /// T3 Code's short name for it, like "Message is too long".
        public var title: String?
        /// What the provider said, like "Claude usage limit reached."
        public var message: String?

        public init(title: String?, message: String?) {
            self.title = title
            self.message = message
        }
    }

    /// The agent's last message, as plain text.
    public var message: String?
    public var failure: Failure?
    /// How long the run took.
    public var duration: TimeInterval?

    public init(message: String? = nil, failure: Failure? = nil, duration: TimeInterval? = nil) {
        self.message = message
        self.failure = failure
        self.duration = duration
    }
}

extension ThreadPage {
    /// What a run ended with: the agent's last message, the error it stopped on, and how
    /// long it ran. With no `runID`, the newest items count.
    public func detail(ofRun runID: String?) -> RunDetail {
        let ownItems = items.filter { runID == nil || $0.runID == runID }
        let message = ownItems.filter { $0.type == "assistant_message" }.max { $0.position < $1.position }
        let error = ownItems.filter { $0.type == "error" }.max { $0.position < $1.position }
        let run = recentRuns.first { $0.runID == runID } ?? (runID == nil ? recentRuns.first : nil)
        var duration: TimeInterval?
        if let startedAt = run?.startedAt, let completedAt = run?.completedAt, completedAt >= startedAt {
            duration = completedAt.timeIntervalSince(startedAt)
        }
        return RunDetail(
            message: message?.text.flatMap(MessagePreview.plainText),
            failure: error.map {
                RunDetail.Failure(title: $0.title?.trimmed.nilIfEmpty, message: $0.text?.trimmed.nilIfEmpty)
            },
            duration: duration
        )
    }
}

/// How long a run took, like "40s", "6m 40s" or "1h 5m".
public enum RunTime {
    public static func text(for seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let secs = total % 60
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        if minutes > 0 { return secs > 0 ? "\(minutes)m \(secs)s" : "\(minutes)m" }
        return "\(secs)s"
    }
}
