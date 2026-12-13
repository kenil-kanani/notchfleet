import Foundation

/// A thread as `t3_thread_list` describes it. Only the fields NotchFleet uses.
public struct ThreadSummary: Decodable, Hashable, Sendable {
    public enum Status: String, Hashable, Sendable {
        case idle, preparing, queued, starting, running, waiting
        case completed, interrupted, failed, cancelled
        case rolledBack = "rolled_back"
        /// A status from a newer T3 Code.
        case unknown
    }

    /// The statuses of threads that are doing something or waiting on you.
    public static let activeStatuses: [Status] = [.preparing, .queued, .starting, .running, .waiting]

    public let threadID: String
    public let title: String
    public let status: Status
    public let waitingForInput: Bool
    public let isSubagent: Bool
    public let updatedAt: Date?

    public init(
        threadID: String,
        title: String = "",
        status: Status,
        waitingForInput: Bool = false,
        isSubagent: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.threadID = threadID
        self.title = title
        self.status = status
        self.waitingForInput = waitingForInput
        self.isSubagent = isSubagent
        self.updatedAt = updatedAt
    }

    /// An agent is busy on it. `waiting` means the agent waits on background work it started,
    /// like a long command, so it's still working.
    public var isWorking: Bool {
        switch status {
        case .preparing, .queued, .starting, .running, .waiting: !waitingForInput
        default: false
        }
    }

    /// An agent waits on a person: a question, an approval, a secret or a sign-in step.
    public var isWaiting: Bool { waitingForInput }

    private enum CodingKeys: String, CodingKey {
        case threadId, title, status, waitingForInput, relationshipToParent, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threadID = try container.decode(String.self, forKey: .threadId)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init) ?? .unknown
        waitingForInput = try container.decodeIfPresent(Bool.self, forKey: .waitingForInput) ?? false
        isSubagent = try container.decodeIfPresent(String.self, forKey: .relationshipToParent) == "subagent"
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt).flatMap(ISODate.parse)
    }
}

/// What `t3_thread_list` returns.
public struct ThreadList: Decodable, Sendable {
    public let threads: [ThreadSummary]
}

/// What `t3_pending_request` returns for `list`: the questions waiting in a thread.
/// Approvals aren't listed.
public struct PendingQuestions: Decodable, Sendable {
    public let requestIds: [String]
}
