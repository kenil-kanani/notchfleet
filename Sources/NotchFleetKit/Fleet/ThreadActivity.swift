import Foundation

/// One step an agent took, for the thread view under the notch: a command it ran, a file it
/// changed, a tool it called, or an error it hit.
public struct ActivityStep: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case command, fileChange, tool, error
    }

    public enum Status: Hashable, Sendable {
        case running, done, failed
    }

    public let id: String
    public let kind: Kind
    public let status: Status
    /// The command, the file's name, the tool's name, or what went wrong.
    public let title: String
    /// Where a changed file is, like `src/config`.
    public let place: String?
    /// What a command printed, a file's diff, or an error's text. Nil when there's none.
    public let output: String?
    /// Whether T3 Code cut the output short.
    public let isCut: Bool
    /// The lines a file change added and removed, when its whole diff came through.
    public let additions: Int?
    public let deletions: Int?

    public init(
        id: String, kind: Kind, status: Status, title: String, place: String? = nil, output: String? = nil,
        isCut: Bool = false, additions: Int? = nil, deletions: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.title = title
        self.place = place
        self.output = output
        self.isCut = isCut
        self.additions = additions
        self.deletions = deletions
    }

    /// Reads a step from a thread's activity. Nil for items that aren't steps, like
    /// messages, reasoning and checkpoints.
    public init?(item: ThreadPage.Item) {
        let text = item.text ?? ""
        let id = item.itemID ?? "position-\(item.position)"
        let status = Self.status(item.status)
        switch item.type {
        case "command_execution":
            let (first, rest) = Self.split(text)
            // T3 Code writes it as "$ command". Lines come trimmed, so a bare "$" has none.
            let command = first == "$" ? "" : (first.hasPrefix("$ ") ? String(first.dropFirst(2)) : first).trimmed
            guard !command.isEmpty else { return nil }
            self.init(id: id, kind: .command, status: status, title: command, output: rest, isCut: item.isCut)
        case "file_change":
            let (path, rest) = Self.split(text)
            guard !path.isEmpty else { return nil }
            let folders = path.split(separator: "/").dropLast().suffix(2)
            let diff = rest.map(Self.dropDiffHeader)
            let counts = item.isCut || diff?.hasPrefix("Error") != false ? nil : Self.count(diff ?? "")
            self.init(
                id: id, kind: .fileChange, status: status, title: (path as NSString).lastPathComponent,
                place: folders.joined(separator: "/").nilIfEmpty, output: diff, isCut: item.isCut,
                additions: counts?.additions, deletions: counts?.deletions)
        case "dynamic_tool":
            let name = item.title?.trimmed.nilIfEmpty ?? Self.toolName(in: text).map(Self.friendlyToolName) ?? "A tool"
            self.init(id: id, kind: .tool, status: status, title: name)
        case "error":
            self.init(
                id: id, kind: .error, status: .failed, title: item.title?.trimmed.nilIfEmpty ?? "Error",
                output: text.trimmed.nilIfEmpty, isCut: item.isCut)
        default:
            return nil
        }
    }

    /// A line of output as the thread view shows it, or a gap where lines were left out.
    public enum OutputLine: Hashable, Sendable {
        case text(String)
        case skipped(Int)
    }

    /// The output, short enough for the notch. A command keeps its first lines and its last,
    /// which usually say how it went. A diff or an error keeps its first lines.
    public var outputLines: [OutputLine] {
        guard let output else { return [] }
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let (head, tail) = kind == .command ? (3, 8) : (12, 0)
        guard lines.count > head + tail + 1 else { return lines.map(OutputLine.text) }
        return lines.prefix(head).map(OutputLine.text) + [.skipped(lines.count - head - tail)]
            + lines.suffix(tail).map(OutputLine.text)
    }

    private static func status(_ raw: String) -> Status {
        switch raw {
        case "failed", "error", "declined", "cancelled", "canceled": .failed
        case "in_progress", "inProgress", "running", "pending", "started": .running
        default: .done
        }
    }

    /// The first line, and the rest without space around it.
    private static func split(_ text: String) -> (first: String, rest: String?) {
        guard let newline = text.firstIndex(of: "\n") else { return (text.trimmed, nil) }
        return (String(text[..<newline]).trimmed, String(text[text.index(after: newline)...]).trimmed.nilIfEmpty)
    }

    /// A unified diff without its `---` and `+++` lines, which only repeat the path.
    private static func dropDiffHeader(_ diff: String) -> String {
        var lines = diff.split(separator: "\n", omittingEmptySubsequences: false)
        while let first = lines.first, first.hasPrefix("--- ") || first.hasPrefix("+++ ") {
            lines.removeFirst()
        }
        return lines.joined(separator: "\n")
    }

    private static func count(_ diff: String) -> (additions: Int, deletions: Int) {
        var counts = (additions: 0, deletions: 0)
        for line in diff.split(separator: "\n") {
            if line.hasPrefix("+") && !line.hasPrefix("+++") {
                counts.additions += 1
            } else if line.hasPrefix("-") && !line.hasPrefix("---") {
                counts.deletions += 1
            }
        }
        return counts
    }

    /// The tool's name from its JSON, which may be cut short.
    private static func toolName(in text: String) -> String? {
        guard let range = text.range(of: #""toolName":"([^"]+)""#, options: .regularExpression) else { return nil }
        return String(text[range].dropFirst(12).dropLast())
    }

    /// `mcp__vercel__list_deployments` as `list deployments`.
    private static func friendlyToolName(_ name: String) -> String {
        guard name.hasPrefix("mcp__") else { return name }
        let tool = name.components(separatedBy: "__").last ?? name
        return tool.replacingOccurrences(of: "_", with: " ")
    }
}

/// A file a run changed, with the lines it added and removed.
public struct ChangedFile: Decodable, Hashable, Sendable {
    public let path: String
    public let additions: Int
    public let deletions: Int

    public init(path: String, additions: Int, deletions: Int) {
        self.path = path
        self.additions = additions
        self.deletions = deletions
    }

    private enum CodingKeys: String, CodingKey {
        case path, additions, deletions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        additions = try container.decodeIfPresent(Int.self, forKey: .additions) ?? 0
        deletions = try container.decodeIfPresent(Int.self, forKey: .deletions) ?? 0
    }

    /// The file's name, without its folders.
    public var name: String { (path as NSString).lastPathComponent }
}

/// What a thread's newest run is doing or did: its newest steps, the agent's latest message,
/// and the files it changed.
public struct ThreadActivity: Hashable, Sendable {
    /// How many steps are kept. The thread view lists the newest.
    public static let stepLimit = 6

    /// The newest steps, oldest first.
    public let steps: [ActivityStep]
    /// The agent's latest message, as plain text.
    public let message: String?
    /// The files the run changed. T3 Code lists them once the run is over.
    public let changedFiles: [ChangedFile]

    public init(steps: [ActivityStep] = [], message: String? = nil, changedFiles: [ChangedFile] = []) {
        self.steps = steps
        self.message = message
        self.changedFiles = changedFiles
    }

    /// Reads a page of a thread's activity. Only the newest run counts, when the page names
    /// it, so a run that just started doesn't show the last one's steps.
    public init(page: ThreadPage) {
        let newestRun = page.recentRuns.first?.runID
        let items = page.items
            .filter { newestRun == nil || $0.runID == newestRun }
            .sorted { $0.position < $1.position }
        steps = Array(items.compactMap(ActivityStep.init(item:)).suffix(Self.stepLimit))
        message = items.last { $0.type == "assistant_message" }?.text.flatMap(MessagePreview.plainText)
        let checkpoint = items.last { $0.type == "checkpoint" && !$0.isCut }
        changedFiles =
            checkpoint?.text
            .flatMap { try? JSONDecoder().decode([ChangedFile].self, from: Data($0.utf8)) } ?? []
    }

    public var isEmpty: Bool { steps.isEmpty && message == nil && changedFiles.isEmpty }

    /// The lines added across the changed files.
    public var additions: Int { changedFiles.reduce(0) { $0 + $1.additions } }
    /// The lines removed across the changed files.
    public var deletions: Int { changedFiles.reduce(0) { $0 + $1.deletions } }
}
