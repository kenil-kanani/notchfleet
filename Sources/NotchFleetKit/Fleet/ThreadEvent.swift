import Foundation

/// The T3 Code events NotchFleet listens to, one push stream each.
public enum ThreadEventType: String, CaseIterable, Sendable {
    case needsInput = "thread.needs_input"
    case inputResolved = "thread.input_resolved"
    case runSettled = "thread.run_settled"
    case guestRequest = "thread.guest_request"
    case guestRequestResolved = "thread.guest_request_resolved"
}

/// A thread event from T3 Code: a turn ended, an agent waits on you, or that wait is over.
public struct ThreadEvent: Decodable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case needsInput(requestID: String, input: InputKind)
        case inputResolved(requestID: String)
        case runSettled(RunOutcome)
        case guestRequest(messageID: String)
        case guestRequestResolved(messageID: String)
    }

    /// `approval` covers commands, file changes and permissions. `userInput` covers questions.
    public enum InputKind: String, Decodable, Hashable, Sendable {
        case userInput = "user_input"
        case approval
    }

    public enum RunOutcome: String, Decodable, Hashable, Sendable {
        case completed
        case failed
        case interrupted
        case cancelled
    }

    public let id: String
    public let threadID: String?
    public let occurredAt: Date?
    /// A subagent's thread. NotchFleet leaves these out.
    public let isSubagentChild: Bool
    /// Who caused it, when T3 Code knows their name, like the guest who sent a message.
    public let actorName: String?
    /// The run that settled, for reading what it ended with.
    public let runID: String?
    public let kind: Kind

    public init(
        id: String, threadID: String?, occurredAt: Date?, isSubagentChild: Bool = false, actorName: String? = nil,
        runID: String? = nil, kind: Kind
    ) {
        self.id = id
        self.threadID = threadID
        self.occurredAt = occurredAt
        self.isSubagentChild = isSubagentChild
        self.actorName = actorName
        self.runID = runID
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey {
        case id, threadId, occurredAt, isSubagentChild, actor, type
        case requestId, kind, outcome, guestMessageId, runId
    }

    private struct Actor: Decodable {
        var label: String?
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        threadID = try container.decodeIfPresent(String.self, forKey: .threadId)
        occurredAt = try container.decodeIfPresent(String.self, forKey: .occurredAt).flatMap(ISODate.parse)
        isSubagentChild = try container.decodeIfPresent(Bool.self, forKey: .isSubagentChild) ?? false
        let actor = try? container.decodeIfPresent(Actor.self, forKey: .actor)
        actorName = actor?.label?.trimmed.nilIfEmpty
        runID = try container.decodeIfPresent(String.self, forKey: .runId)

        let type = try container.decode(String.self, forKey: .type)
        switch ThreadEventType(rawValue: type) {
        case .needsInput:
            kind = .needsInput(
                requestID: try container.decode(String.self, forKey: .requestId),
                input: try container.decode(InputKind.self, forKey: .kind)
            )
        case .inputResolved:
            kind = .inputResolved(requestID: try container.decode(String.self, forKey: .requestId))
        case .runSettled:
            kind = .runSettled(try container.decode(RunOutcome.self, forKey: .outcome))
        case .guestRequest:
            kind = .guestRequest(messageID: try container.decode(String.self, forKey: .guestMessageId))
        case .guestRequestResolved:
            kind = .guestRequestResolved(messageID: try container.decode(String.self, forKey: .guestMessageId))
        case nil:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container, debugDescription: "NotchFleet doesn't use \(type) events")
        }
    }
}

/// Reads T3 Code's timestamps, like `2026-12-13T07:58:12.159Z`.
enum ISODate {
    static func parse(_ text: String) -> Date? {
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(text, strategy: Date.ISO8601FormatStyle())
    }
}
