import Foundation

/// Something an agent is waiting on you for.
public struct AttentionItem: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// A question you can answer from the notch.
        case question
        /// An approval, which opens in T3 Code.
        case approval
        /// A wait that sends no event, like a secret, a machine link or a sign-in step. It's
        /// finished in T3 Code too.
        case wait
        /// A guest's message waiting to be sent.
        case guestRequest
    }

    /// The request's ID in T3 Code.
    public let id: String
    /// The thread the request belongs to.
    public let threadID: String
    public let kind: Kind
    public let arrivedAt: Date
    /// Who asked, when it isn't the agent, like the guest who sent a message.
    public let askedBy: String?

    public init(id: String, threadID: String, kind: Kind, arrivedAt: Date, askedBy: String? = nil) {
        self.id = id
        self.threadID = threadID
        self.kind = kind
        self.arrivedAt = arrivedAt
        self.askedBy = askedBy
    }
}

/// Everything waiting on you, oldest first, so whoever asked first gets an answer first.
public struct AttentionQueue: Hashable, Sendable {
    public private(set) var items: [AttentionItem] = []

    public init() {}

    /// The request to show now.
    public var current: AttentionItem? { items.first }
    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// Adds a request in arrival order. Returns `false` if it's already in the queue.
    @discardableResult
    public mutating func insert(_ item: AttentionItem) -> Bool {
        guard !items.contains(where: { $0.id == item.id }) else { return false }
        let index = items.firstIndex { $0.arrivedAt > item.arrivedAt } ?? items.endIndex
        items.insert(item, at: index)
        return true
    }

    /// Removes a request once it's answered, here or in T3 Code.
    @discardableResult
    public mutating func remove(id: String) -> AttentionItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: index)
    }

    /// Removes every request from a thread, such as when the thread is stopped or deleted.
    public mutating func removeAll(threadID: String) {
        items.removeAll { $0.threadID == threadID }
    }
}

extension AttentionItem.Kind {
    /// The Peek status for this kind of request.
    public var peekStatus: PeekStatus {
        switch self {
        case .question: .question
        case .approval, .wait: .approval
        case .guestRequest: .guestRequest
        }
    }
}
