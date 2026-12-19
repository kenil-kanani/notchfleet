import Foundation

/// A page of a thread from `t3_thread_read`: its newest items, and its latest runs.
public struct ThreadPage: Decodable, Sendable {
    public struct Item: Decodable, Sendable {
        public let position: Int
        public let type: String
        public let status: String
        public let title: String?
        public let text: String?
        /// The run that made it.
        public let runID: String?
        public let itemID: String?
        /// Whether T3 Code cut `text` short.
        public let isCut: Bool

        public init(
            position: Int, type: String, status: String, title: String? = nil, text: String?, runID: String? = nil,
            itemID: String? = nil, isCut: Bool = false
        ) {
            self.position = position
            self.type = type
            self.status = status
            self.title = title
            self.text = text
            self.runID = runID
            self.itemID = itemID
            self.isCut = isCut
        }

        private enum CodingKeys: String, CodingKey {
            case position, type, status, title, text
            case runID = "runId"
            case itemID = "itemId"
            case isCut = "textTruncated"
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            position = try container.decode(Int.self, forKey: .position)
            type = try container.decode(String.self, forKey: .type)
            status = try container.decode(String.self, forKey: .status)
            title = try container.decodeIfPresent(String.self, forKey: .title)
            text = try container.decodeIfPresent(String.self, forKey: .text)
            runID = try container.decodeIfPresent(String.self, forKey: .runID)
            itemID = try container.decodeIfPresent(String.self, forKey: .itemID)
            isCut = try container.decodeIfPresent(Bool.self, forKey: .isCut) ?? false
        }
    }

    public struct Run: Decodable, Sendable {
        public let runID: String
        public let startedAt: Date?
        public let completedAt: Date?

        public init(runID: String, startedAt: Date?, completedAt: Date?) {
            self.runID = runID
            self.startedAt = startedAt
            self.completedAt = completedAt
        }

        private enum CodingKeys: String, CodingKey {
            case runID = "runId"
            case startedAt, completedAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            runID = try container.decode(String.self, forKey: .runID)
            startedAt = try container.decodeIfPresent(String.self, forKey: .startedAt).flatMap(ISODate.parse)
            completedAt = try container.decodeIfPresent(String.self, forKey: .completedAt).flatMap(ISODate.parse)
        }
    }

    public let items: [Item]
    public let recentRuns: [Run]

    public init(items: [Item], recentRuns: [Run] = []) {
        self.items = items
        self.recentRuns = recentRuns
    }

    private enum CodingKeys: String, CodingKey {
        case items, recentRuns
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decode([Item].self, forKey: .items)
        recentRuns = try container.decodeIfPresent([Run].self, forKey: .recentRuns) ?? []
    }
}
