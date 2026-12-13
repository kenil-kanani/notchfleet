import Foundation

/// Keeps track of what your agents are doing, from T3 Code's thread list and its events.
///
/// Events arrive the moment something happens. The thread list is the truth: NotchFleet
/// rebuilds from it on start and every few seconds, because events can be missed while
/// it's asleep or offline, and some waits (secrets, machine links, sign-in steps) send none.
public struct FleetTracker: Sendable {
    public private(set) var attention = AttentionQueue()
    public private(set) var runningThreadIDs: Set<String> = []
    /// When each request was first seen here, by this Mac's clock.
    private var noticedAt: [String: Date] = [:]

    public init() {}

    public var runningThreads: Int { runningThreadIDs.count }

    /// Whether events or the pending question list already explain a thread's wait.
    public func hasRequests(inThread threadID: String) -> Bool {
        attention.items.contains { $0.threadID == threadID && $0.kind != .guestRequest && !Self.isWait($0.id) }
    }

    /// Applies a fresh thread list.
    ///
    /// - Parameters:
    ///   - threads: Active threads from `t3_thread_list`.
    ///   - pendingQuestions: Question IDs per waiting thread, from `t3_pending_request`.
    ///   - takenAt: When the list was asked for. Requests noticed after that are kept even if
    ///     the list doesn't show them yet.
    public mutating func apply(_ threads: [ThreadSummary], pendingQuestions: [String: [String]] = [:], takenAt: Date) {
        let threads = threads.filter { !$0.isSubagent }
        runningThreadIDs = Set(threads.filter(\.isWorking).map(\.threadID))
        let waiting = Set(threads.filter(\.isWaiting).map(\.threadID))

        // Drop requests from threads that no longer wait. Guest requests don't show in the
        // list, so only their own events remove them.
        for item in attention.items where item.kind != .guestRequest && !waiting.contains(item.threadID) {
            if noticedAt[item.id, default: .distantPast] < takenAt { remove(id: item.id) }
        }

        for thread in threads where thread.isWaiting {
            for requestID in pendingQuestions[thread.threadID] ?? [] {
                remove(id: Self.waitID(thread.threadID))
                insert(
                    AttentionItem(
                        id: requestID, threadID: thread.threadID, kind: .question,
                        arrivedAt: thread.updatedAt ?? takenAt),
                    at: takenAt
                )
            }
            // A wait with nothing behind it: a secret, a machine link or a sign-in step.
            // Like an approval, it's handled in T3 Code.
            if !attention.items.contains(where: { $0.threadID == thread.threadID && $0.kind != .guestRequest }) {
                insert(
                    AttentionItem(
                        id: Self.waitID(thread.threadID), threadID: thread.threadID, kind: .approval,
                        arrivedAt: thread.updatedAt ?? takenAt),
                    at: takenAt
                )
            }
        }
    }

    /// Applies an event. Returns the result when a main thread's run finished or failed.
    @discardableResult
    public mutating func apply(_ event: ThreadEvent, at now: Date) -> FleetState.RunResult? {
        guard !event.isSubagentChild, let threadID = event.threadID else { return nil }
        let arrivedAt = event.occurredAt ?? now

        switch event.kind {
        case .needsInput(let requestID, let input):
            remove(id: Self.waitID(threadID))
            runningThreadIDs.remove(threadID)
            let kind: AttentionItem.Kind = input == .userInput ? .question : .approval
            insert(AttentionItem(id: requestID, threadID: threadID, kind: kind, arrivedAt: arrivedAt), at: now)
        case .inputResolved(let requestID):
            remove(id: requestID)
        case .guestRequest(let messageID):
            insert(
                AttentionItem(
                    id: Self.guestID(messageID), threadID: threadID, kind: .guestRequest, arrivedAt: arrivedAt),
                at: now
            )
        case .guestRequestResolved(let messageID):
            remove(id: Self.guestID(messageID))
        case .runSettled(let outcome):
            runningThreadIDs.remove(threadID)
            // A finished run can't still be waiting on you.
            for item in attention.items where item.threadID == threadID && item.kind != .guestRequest {
                remove(id: item.id)
            }
            switch outcome {
            case .completed: return .finished
            case .failed: return .failed
            case .interrupted, .cancelled: return nil
            }
        }
        return nil
    }

    /// Removes a request NotchFleet answered itself, before T3 Code's event arrives.
    public mutating func resolve(_ requestID: String) {
        remove(id: requestID)
    }

    /// Forgets guest requests, for when their events may have been missed.
    public mutating func forgetGuestRequests() {
        for item in attention.items where item.kind == .guestRequest { remove(id: item.id) }
    }

    /// Forgets everything, for when NotchFleet signs out.
    public mutating func reset() {
        self = FleetTracker()
    }

    // MARK: Helpers

    private mutating func insert(_ item: AttentionItem, at now: Date) {
        if attention.insert(item) { noticedAt[item.id] = now }
    }

    private mutating func remove(id: String) {
        attention.remove(id: id)
        noticedAt[id] = nil
    }

    private static func waitID(_ threadID: String) -> String { "wait:\(threadID)" }
    private static func guestID(_ messageID: String) -> String { "guest:\(messageID)" }
    private static func isWait(_ id: String) -> Bool { id.hasPrefix("wait:") }
}
