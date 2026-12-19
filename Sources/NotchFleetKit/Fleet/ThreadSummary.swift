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
    /// When the thread was made. It doesn't change, so it keeps lists in a steady order.
    public let createdAt: Date?
    /// The thread's newest run, for reading when it started.
    public let latestRunID: String?
    public let projectID: String?
    /// The provider running the thread, like `claudeAgent` or `codex`.
    public let providerInstanceID: String?
    /// The model's ID, like `claude-opus-5-5`.
    public let model: String?
    /// The thread's access mode, like `full-access`. Answers need a sign-in at this level.
    public let runtimeMode: String?

    public init(
        threadID: String,
        title: String = "",
        status: Status,
        waitingForInput: Bool = false,
        isSubagent: Bool = false,
        updatedAt: Date? = nil,
        createdAt: Date? = nil,
        latestRunID: String? = nil,
        projectID: String? = nil,
        providerInstanceID: String? = nil,
        model: String? = nil,
        runtimeMode: String? = nil
    ) {
        self.threadID = threadID
        self.title = title
        self.status = status
        self.waitingForInput = waitingForInput
        self.isSubagent = isSubagent
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.latestRunID = latestRunID
        self.projectID = projectID
        self.providerInstanceID = providerInstanceID
        self.model = model
        self.runtimeMode = runtimeMode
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
        case threadId, title, status, waitingForInput, relationshipToParent, updatedAt, createdAt, latestRunId
        case projectId, providerInstanceId, model, runtimeMode
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threadID = try container.decode(String.self, forKey: .threadId)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init) ?? .unknown
        waitingForInput = try container.decodeIfPresent(Bool.self, forKey: .waitingForInput) ?? false
        isSubagent = try container.decodeIfPresent(String.self, forKey: .relationshipToParent) == "subagent"
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt).flatMap(ISODate.parse)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt).flatMap(ISODate.parse)
        latestRunID = try container.decodeIfPresent(String.self, forKey: .latestRunId)
        projectID = try container.decodeIfPresent(String.self, forKey: .projectId)
        providerInstanceID = try container.decodeIfPresent(String.self, forKey: .providerInstanceId)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        runtimeMode = try container.decodeIfPresent(String.self, forKey: .runtimeMode)
    }
}

/// What `t3_thread_list` returns.
public struct ThreadList: Decodable, Sendable {
    public let threads: [ThreadSummary]
}

/// A project as `t3_project_list` describes it.
public struct ProjectSummary: Decodable, Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// What `t3_project_list` returns.
public struct ProjectList: Decodable, Sendable {
    public let projects: [ProjectSummary]
    public let nextCursor: Int?
}

/// What `t3_pending_request` returns for `list`: the questions waiting in a thread.
/// Approvals aren't listed.
public struct PendingQuestions: Decodable, Sendable {
    public let requestIds: [String]
}
