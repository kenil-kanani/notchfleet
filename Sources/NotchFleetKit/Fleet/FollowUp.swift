import Foundation

/// A message for a thread whose run just finished, typed on its Done card.
public struct FollowUpDraft: Hashable, Sendable {
    /// What's typed so far.
    public var text: String
    /// Goes with the message, so a retry after a lost reply never sends it twice.
    public let clientRequestID: String

    public init(text: String = "", clientRequestID: String = UUID().uuidString) {
        self.text = text
        self.clientRequestID = clientRequestID
    }

    /// The message as it's sent, without space around it. Nil while there's nothing to send.
    public var message: String? { text.trimmed.nilIfEmpty }

    /// The arguments for `t3_thread_send`, or nil while there's nothing to send.
    ///
    /// `queue` starts a new turn, the same as sending in T3 Code. If another run started in
    /// the meantime, the message waits for it instead of steering it.
    public func arguments(threadID: String) -> [String: JSONValue]? {
        guard let message else { return nil }
        return [
            "threadId": .string(threadID), "message": .string(message), "mode": .string("queue"),
            "clientRequestId": .string(clientRequestID),
        ]
    }
}
