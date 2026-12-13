/// The answers you're filling in for one request. A request can hold several questions,
/// which page like T3 Code's question panel: Previous, Next question, then Submit answers.
public struct QuestionForm: Hashable, Sendable {
    public let requestID: String
    public let questions: [UserQuestion]
    /// The question on screen.
    public private(set) var index = 0
    private var drafts: [String: QuestionDraft]

    public init(_ request: QuestionRequest) {
        requestID = request.requestID
        questions = request.questions
        drafts = Dictionary(request.questions.map { ($0.id, $0.emptyDraft) }, uniquingKeysWith: { first, _ in first })
    }

    public var current: UserQuestion? {
        questions.indices.contains(index) ? questions[index] : nil
    }

    public var isFirst: Bool { index == 0 }
    public var isLast: Bool { index >= questions.count - 1 }

    /// "2/3" when the request holds more than one question.
    public var counter: String? {
        questions.count > 1 ? "\(index + 1)/\(questions.count)" : nil
    }

    /// The label for the main button, as T3 Code words it.
    public var primaryTitle: String {
        if !isLast { return "Next question" }
        return isFirst ? "Submit answer" : "Submit answers"
    }

    // MARK: Current question

    public var customAnswer: String {
        current.flatMap { drafts[$0.id]?.customAnswer } ?? ""
    }

    public func isSelected(_ option: UserQuestion.Option) -> Bool {
        guard let question = current else { return false }
        return question.isSelected(option.answerValue, in: draft(for: question))
    }

    /// Picks or checks an option.
    public mutating func toggle(_ option: UserQuestion.Option) {
        guard let question = current else { return }
        drafts[question.id] = question.toggling(option.answerValue, in: draft(for: question))
    }

    /// Picks the option with this number key, 1 to 9. Returns `false` if there's no such option.
    @discardableResult
    public mutating func toggle(number: Int) -> Bool {
        guard let options = current?.options, (1...min(9, options.count)).contains(number) else { return false }
        toggle(options[number - 1])
        return true
    }

    public mutating func type(_ text: String) {
        guard let question = current else { return }
        drafts[question.id] = question.typing(text, in: draft(for: question))
    }

    /// Whether the question on screen has an answer, so you can move on.
    public var canAdvance: Bool {
        guard let question = current else { return false }
        return question.answer(for: draft(for: question)) != nil || question.required == false
    }

    // MARK: Paging

    public mutating func next() {
        guard !isLast, canAdvance else { return }
        index += 1
    }

    public mutating func previous() {
        guard !isFirst else { return }
        index -= 1
    }

    // MARK: Answers

    /// Every answer, keyed by question ID, or `nil` while a question still needs one.
    /// An optional question left blank gets no entry, as in T3 Code.
    public var answers: [String: QuestionAnswer]? {
        var answers: [String: QuestionAnswer] = [:]
        for question in questions {
            if let answer = question.answer(for: draft(for: question)) {
                answers[question.id] = answer
            } else if question.required != false {
                return nil
            }
        }
        return answers
    }

    /// The answers as `t3_pending_request` takes them.
    public var answersJSON: JSONValue? {
        answers.map { .object($0.mapValues(\.json)) }
    }

    /// The answers in words, one line per question, for showing what was sent.
    public var summary: String {
        guard let answers else { return "" }
        return questions.compactMap { question -> String? in
            switch answers[question.id] {
            case .text(let text):
                let label = question.options.first { $0.answerValue == text }?.label ?? text
                return label.isEmpty ? nil : label
            case .choices(let values):
                let labels = values.map { value in question.options.first { $0.answerValue == value }?.label ?? value }
                return labels.isEmpty ? "None of these" : labels.joined(separator: ", ")
            case nil:
                return nil
            }
        }
        .joined(separator: "\n")
    }

    private func draft(for question: UserQuestion) -> QuestionDraft {
        drafts[question.id] ?? question.emptyDraft
    }
}
