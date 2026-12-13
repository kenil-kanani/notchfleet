import Foundation

/// A question an agent asked, as `t3_pending_request` reads it.
public struct UserQuestion: Decodable, Hashable, Sendable, Identifiable {
    public struct Option: Decodable, Hashable, Sendable {
        public let label: String
        public let description: String
        /// What the answer sends for this option. `nil` sends the label.
        public let value: String?

        public init(label: String, description: String = "", value: String? = nil) {
            self.label = label
            self.description = description
            self.value = value
        }

        /// What picking this option sends, as T3 Code sends it.
        public var answerValue: String { value ?? label.trimmed }

        private enum CodingKeys: String, CodingKey { case label, description, value }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            label = try container.decode(String.self, forKey: .label)
            description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
            value = try container.decodeIfPresent(String.self, forKey: .value)
        }
    }

    public let id: String
    /// A short title for the question, like "Snapshots".
    public let header: String
    public let question: String
    public let options: [Option]
    public let multiSelect: Bool
    /// Whether you may type your own answer instead of picking an option.
    public let allowsCustomAnswer: Bool
    /// Text to start the answer with.
    public let initialAnswer: String?
    /// Whether the agent needs an answer. `nil` when it didn't say.
    public let required: Bool?
    /// The fewest options to check on a multiple choice question, when the agent set one.
    public let minSelections: Int?

    public init(
        id: String,
        header: String = "",
        question: String,
        options: [Option] = [],
        multiSelect: Bool = false,
        allowsCustomAnswer: Bool = true,
        initialAnswer: String? = nil,
        required: Bool? = nil,
        minSelections: Int? = nil
    ) {
        self.id = id
        self.header = header
        self.question = question
        self.options = options
        self.multiSelect = multiSelect
        self.allowsCustomAnswer = allowsCustomAnswer
        self.initialAnswer = initialAnswer
        self.required = required
        self.minSelections = minSelections
    }

    private enum CodingKeys: String, CodingKey {
        case id, header, question, options, multiSelect, allowCustomAnswer, initialAnswer, required, minSelections
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        header = try container.decodeIfPresent(String.self, forKey: .header) ?? ""
        question = try container.decode(String.self, forKey: .question)
        options = try container.decodeIfPresent([Option].self, forKey: .options) ?? []
        multiSelect = try container.decodeIfPresent(Bool.self, forKey: .multiSelect) ?? false
        // T3 Code allows a typed answer unless the agent turned it off.
        allowsCustomAnswer = try container.decodeIfPresent(Bool.self, forKey: .allowCustomAnswer) ?? true
        initialAnswer = try container.decodeIfPresent(String.self, forKey: .initialAnswer)
        required = try container.decodeIfPresent(Bool.self, forKey: .required)
        minSelections = try container.decodeIfPresent(Int.self, forKey: .minSelections)
    }
}

/// What `t3_pending_request` returns for `read`: every question in one request.
public struct QuestionRequest: Decodable, Hashable, Sendable {
    public let requestID: String
    public let questions: [UserQuestion]

    public init(requestID: String, questions: [UserQuestion]) {
        self.requestID = requestID
        self.questions = questions
    }

    private enum CodingKeys: String, CodingKey { case requestId, questions }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requestID = try container.decode(String.self, forKey: .requestId)
        questions = try container.decode([UserQuestion].self, forKey: .questions)
    }
}

/// An answer to one question, in the shape T3 Code expects.
public enum QuestionAnswer: Hashable, Sendable {
    /// A picked option's value, or typed text.
    case text(String)
    /// The checked options of a multiple choice question.
    case choices([String])

    public var json: JSONValue {
        switch self {
        case .text(let text): .string(text)
        case .choices(let values): .array(values.map(JSONValue.string))
        }
    }
}

/// What you've picked or typed for one question so far.
public struct QuestionDraft: Hashable, Sendable {
    /// Picked option values, in the order they were picked.
    public var selected: [String]
    /// Typed text. `nil` until something is typed, unless the question starts with text.
    public var customAnswer: String?

    public init(selected: [String] = [], customAnswer: String? = nil) {
        self.selected = selected
        self.customAnswer = customAnswer
    }
}

// The rules below follow T3 Code's own question panel
// (packages/client-runtime/src/state/pendingUserInput.ts), so an answer from the notch is
// exactly the answer T3 Code would send.
extension UserQuestion {
    /// The answer to send, or `nil` while the question still needs one.
    public func answer(for draft: QuestionDraft) -> QuestionAnswer? {
        // Typed text can't stand in for a required number of checked options.
        let selectionsRequired = multiSelect && required == true && minSelections != nil
        let custom: String? =
            if !allowsCustomAnswer {
                nil
            } else if initialAnswer != nil {
                draft.customAnswer
            } else {
                draft.customAnswer.map(\.trimmed).flatMap { $0.isEmpty ? nil : $0 }
            }
        if let custom, !custom.isEmpty, !selectionsRequired { return .text(custom) }
        if required == false && options.isEmpty { return .text("") }

        let selected = offered(draft.selected)
        if multiSelect {
            // Checking nothing answers "none of these", unless the agent needs a choice.
            if selected.isEmpty {
                if selectionsRequired { return nil }
                if let custom { return .text(custom) }
                return required == true ? nil : .choices([])
            }
            return selected.count >= (minSelections ?? 1) ? .choices(selected) : nil
        }
        if let first = selected.first { return .text(first) }
        return custom.map(QuestionAnswer.text)
    }

    /// Picks an option, or checks and unchecks it on a multiple choice question.
    /// Picking clears typed text.
    public func toggling(_ value: String, in draft: QuestionDraft) -> QuestionDraft {
        guard let value = offeredValue(value) else { return draft }
        guard multiSelect else { return QuestionDraft(selected: [value], customAnswer: "") }
        var selected = offered(draft.selected)
        if let index = selected.firstIndex(of: value) {
            selected.remove(at: index)
        } else {
            selected.append(value)
        }
        return QuestionDraft(selected: selected, customAnswer: "")
    }

    /// Sets typed text. Typing something clears picked options, since the text is the answer.
    public func typing(_ text: String, in draft: QuestionDraft) -> QuestionDraft {
        guard allowsCustomAnswer else { return draft }
        let keepsSelection = initialAnswer == nil && text.trimmed.isEmpty
        return QuestionDraft(selected: keepsSelection ? offered(draft.selected) : [], customAnswer: text)
    }

    /// Whether an option shows as picked. Typed text wins over picked options.
    public func isSelected(_ value: String, in draft: QuestionDraft) -> Bool {
        if allowsCustomAnswer, let custom = draft.customAnswer, !custom.trimmed.isEmpty { return false }
        guard let value = offeredValue(value) else { return false }
        return offered(draft.selected).contains(value)
    }

    /// The draft a question starts with.
    public var emptyDraft: QuestionDraft {
        QuestionDraft(customAnswer: allowsCustomAnswer ? initialAnswer : nil)
    }

    /// The value as sent, if it names an offered option. Values match exactly; options
    /// without a value match by label.
    private func offeredValue(_ value: String) -> String? {
        if options.contains(where: { $0.value == value }) { return value }
        let label = value.trimmed
        guard !label.isEmpty, options.contains(where: { $0.value == nil && $0.label.trimmed == label }) else {
            return nil
        }
        return label
    }

    /// Picked values that name an offered option, without repeats, in the order picked.
    private func offered(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap(offeredValue).filter { seen.insert($0).inserted }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
