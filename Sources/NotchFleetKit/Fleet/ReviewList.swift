import Foundation

/// Runs that ended by themselves and haven't been looked at, newest first, for the fleet
/// view's Ready for review section.
///
/// A run stays until it's opened or cleared in NotchFleet, its thread starts another run, or
/// it's older than `keepFor`. Only each thread's latest run is kept, at most `limit` of them.
/// NotchFleet can't see what you read in T3 Code itself, so the age limit keeps the list from
/// filling up with runs you already looked at there.
public struct ReviewList: Hashable, Sendable {
    public static let limit = 10
    public static let keepFor: TimeInterval = 12 * 60 * 60

    public private(set) var runs: [EndedRun] = []

    public init() {}

    public var isEmpty: Bool { runs.isEmpty }

    /// Whether a thread's run waits here.
    public func contains(threadID: String) -> Bool {
        runs.contains { $0.threadID == threadID }
    }

    public mutating func add(_ run: EndedRun) {
        runs.removeAll { $0.threadID == run.threadID }
        runs.insert(run, at: 0)
        if runs.count > Self.limit { runs.removeLast(runs.count - Self.limit) }
    }

    public mutating func remove(threadID: String) {
        runs.removeAll { $0.threadID == threadID }
    }

    public mutating func removeAll() {
        runs = []
    }

    /// Drops runs whose thread started another run since, and runs older than `keepFor`.
    ///
    /// A thread that's still listed with the same run is kept: the list can lag a moment
    /// behind the event that said the run ended.
    public mutating func prune(activeThreads: [ThreadSummary], at now: Date) {
        let latestRuns = Dictionary(
            activeThreads.map { ($0.threadID, $0.latestRunID) }, uniquingKeysWith: { _, last in last })
        runs.removeAll { run in
            if now.timeIntervalSince(run.endedAt) > Self.keepFor { return true }
            guard let listed = latestRuns[run.threadID], let latest = listed else { return false }
            return latest != run.runID
        }
    }
}
