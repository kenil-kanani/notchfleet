import Foundation

/// Names and links for what a card shows about a thread.
public enum AgentNames {
    /// The agent's name for sentences like "Answer sent to Claude", from the thread's provider.
    public static func agent(provider: String?) -> String {
        guard let provider = provider?.lowercased() else { return "the agent" }
        let known: [(prefix: String, name: String)] = [
            ("claude", "Claude"), ("codex", "Codex"), ("cursor", "Cursor"), ("opencode", "OpenCode"),
            ("gemini", "Gemini"), ("copilot", "Copilot"), ("amp", "Amp"),
        ]
        return known.first { provider.hasPrefix($0.prefix) }?.name ?? "the agent"
    }

    /// A model ID in words: `claude-opus-5-5` reads "Claude Opus 5.5" and `gpt-5.5` reads "GPT-5.5".
    public static func model(_ id: String) -> String {
        var words: [String] = []
        var version: [String] = []
        func endVersion() {
            if !version.isEmpty { words.append(version.joined(separator: ".")) }
            version = []
        }
        for token in id.split(separator: "-").map(String.init) where !token.isEmpty {
            if token.allSatisfy({ $0.isNumber || $0 == "." }) {
                // A long run of digits is a release date, which is noise here.
                if token.count < 6 { version.append(token) }
            } else {
                endVersion()
                words.append(token.lowercased() == "gpt" ? "GPT" : token.prefix(1).uppercased() + token.dropFirst())
            }
        }
        endVersion()
        var name = words.joined(separator: " ")
        if name.hasPrefix("GPT ") { name = "GPT-" + name.dropFirst(4) }
        return name
    }
}

/// Links that open T3 Code at a thread.
public enum T3Link {
    /// Opens the thread in the T3 Code app.
    public static func thread(_ threadID: String, environmentID: String) -> URL? {
        URL(string: "t3code://threads/\(segment(environmentID))/\(segment(threadID))")
    }

    /// Opens the thread from the web, which offers the app too. For when the app isn't installed.
    public static func hostedThread(_ threadID: String, environmentID: String) -> URL? {
        URL(string: "https://app.t3.codes/threads/\(segment(environmentID))/\(segment(threadID))")
    }

    private static func segment(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? id
    }
}

extension AccessLevel {
    /// Whether T3 Code takes answers from this sign-in on a thread with this access mode, or
    /// `nil` when only T3 Code can tell.
    ///
    /// T3 Code only takes answers from apps signed in at the thread's level or higher. A
    /// partial sign-in covers Supervised threads, and never Full access ones.
    public func canAnswer(runtimeMode: String?) -> Bool? {
        switch self {
        case .readOnly: false
        case .full: true
        case .partial:
            switch runtimeMode {
            case "approval-required": true
            case "full-access": false
            default: nil
            }
        }
    }
}
