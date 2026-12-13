import Foundation

/// What a request that's finished in T3 Code asks for, so its card can say so before you
/// switch. Read from the thread's recent activity, since T3 Code's events only carry IDs.
public enum RequestDetail: Equatable, Sendable {
    /// An approval. T3 Code gives the command, files or app request as `prompt`, followed by
    /// its reason if it has one. When it has no prompt it names only the `kind`, maybe with a
    /// `reason`.
    case approval(prompt: String?, kind: ApprovalKind?, reason: String?)
    /// A secret the agent asked for, by its name.
    case secret(name: String?)
    /// A machine the agent asked to link, by its address.
    case machineLink(address: String?)
    /// The agent asked to move the thread, maybe to a named machine.
    case move(to: String?)
    /// The agent asked to send a report to the T3 team.
    case feedback

    /// What an approval is for, as T3 Code names it.
    public enum ApprovalKind: String, Sendable {
        case command
        case fileRead = "file-read"
        case fileChange = "file-change"
        case appRequest = "mcp-elicitation"
        case permission
    }
}

/// A page of a thread's activity from `t3_thread_read`.
public struct ThreadActivity: Decodable, Sendable {
    public struct Item: Decodable, Sendable {
        public let position: Int
        public let type: String
        public let status: String
        public let text: String?

        public init(position: Int, type: String, status: String, text: String?) {
            self.position = position
            self.type = type
            self.status = status
            self.text = text
        }
    }

    public let items: [Item]

    public init(items: [Item]) {
        self.items = items
    }

    /// The approval the thread waits on, if the page has it.
    public var waitingApproval: RequestDetail? {
        newestWaiting(of: ["approval_request"]).map { Self.approval(from: $0.text) }
    }

    /// The secret, machine link, move or report the thread waits on, if the page has it.
    public var waitingRequest: RequestDetail? {
        guard let item = newestWaiting(of: ["secret_request", "link_request", "handoff_request", "feedback_request"])
        else { return nil }
        let text = item.text ?? ""
        switch item.type {
        case "secret_request":
            return .secret(name: Self.subject(of: text, after: "Asked the user for "))
        case "link_request":
            let address = Self.subject(of: text, after: "Asked the user to link ")
            return .machineLink(address: address == "an environment" ? nil : address)
        case "handoff_request":
            return .move(to: Self.subject(of: text, after: "Asked the user to move this thread to "))
        default:
            return .feedback
        }
    }

    private func newestWaiting(of types: Set<String>) -> Item? {
        items.filter { types.contains($0.type) && $0.status == "waiting" }.max { $0.position < $1.position }
    }

    /// T3 Code writes an approval as its prompt, or else its kind, then its reason, a line each.
    static func approval(from text: String?) -> RequestDetail {
        let text = text?.trimmed ?? ""
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        if let first = lines.first, let kind = RequestDetail.ApprovalKind(rawValue: String(first).trimmed) {
            let reason = lines.count > 1 ? String(lines[1]).trimmed.nilIfEmpty : nil
            return .approval(prompt: nil, kind: kind, reason: reason)
        }
        // A prompt can span lines, like a long command, so the reason can't be told apart.
        return .approval(prompt: text.nilIfEmpty, kind: nil, reason: nil)
    }

    /// The part of `Asked the user for NAME: pending.` between the prefix and the status.
    static func subject(of text: String, after prefix: String) -> String? {
        guard text.hasPrefix(prefix), let colon = text.range(of: ": ", options: .backwards) else { return nil }
        guard colon.lowerBound >= text.index(text.startIndex, offsetBy: prefix.count) else { return nil }
        return String(text[text.index(text.startIndex, offsetBy: prefix.count)..<colon.lowerBound]).trimmed.nilIfEmpty
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
