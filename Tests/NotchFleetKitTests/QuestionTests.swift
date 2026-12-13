import Foundation
import Testing

@testable import NotchFleetKit

struct UserQuestionTests {
    private let single = UserQuestion(
        id: "q1",
        header: "Snapshots",
        question: "Should I also update the snapshot files?",
        options: [
            .init(label: "Update them", description: "Re-record the 12 snapshots that changed"),
            .init(label: "Leave them", description: "Keep them", value: "leave"),
        ]
    )

    private let multi = UserQuestion(
        id: "q2",
        question: "Which checks must pass?",
        options: [.init(label: "Unit tests"), .init(label: "Lint"), .init(label: "End-to-end tests")],
        multiSelect: true
    )

    @Test func decodesARequestAsTheToolSendsIt() throws {
        let json = """
            {"requestId": "req-1", "questions": [
              {"id": "q1", "header": "Checks", "question": "Which checks?", "multiSelect": true,
               "options": [{"label": "Lint", "description": "Fast"}, {"label": "Tests", "description": "", "value": "t"}]},
              {"id": "q2", "header": "Notes", "question": "Anything else?", "options": [],
               "allowCustomAnswer": true, "required": false}
            ]}
            """
        let request = try JSONDecoder().decode(QuestionRequest.self, from: Data(json.utf8))
        #expect(request.requestID == "req-1")
        #expect(request.questions.count == 2)
        #expect(request.questions[0].multiSelect)
        #expect(request.questions[0].allowsCustomAnswer)
        #expect(request.questions[0].options.map(\.answerValue) == ["Lint", "t"])
        #expect(request.questions[1].required == false)
    }

    @Test func aPickedOptionSendsItsValueOrItsLabel() {
        var draft = single.emptyDraft
        #expect(single.answer(for: draft) == nil)
        draft = single.toggling("Update them", in: draft)
        #expect(single.answer(for: draft) == .text("Update them"))
        draft = single.toggling("leave", in: draft)
        #expect(single.answer(for: draft) == .text("leave"))
        #expect(single.isSelected("leave", in: draft))
        #expect(!single.isSelected("Update them", in: draft))
    }

    @Test func typingReplacesThePickAndPickingClearsTheTyping() {
        var draft = single.toggling("leave", in: single.emptyDraft)
        draft = single.typing("  Only the checkout ones  ", in: draft)
        #expect(single.answer(for: draft) == .text("Only the checkout ones"))
        #expect(!single.isSelected("leave", in: draft))
        draft = single.toggling("Update them", in: draft)
        #expect(draft.customAnswer == "")
        #expect(single.answer(for: draft) == .text("Update them"))
    }

    @Test func blankTypingKeepsThePick() {
        var draft = single.toggling("leave", in: single.emptyDraft)
        draft = single.typing("   ", in: draft)
        #expect(single.answer(for: draft) == .text("leave"))
    }

    @Test func unknownOptionsAreIgnored() {
        let draft = single.toggling("Something else", in: single.emptyDraft)
        #expect(draft == single.emptyDraft)
        #expect(single.answer(for: QuestionDraft(selected: ["nope"])) == nil)
    }

    @Test func multipleChoiceKeepsThePickingOrder() {
        var draft = multi.emptyDraft
        draft = multi.toggling("Lint", in: draft)
        draft = multi.toggling("Unit tests", in: draft)
        #expect(multi.answer(for: draft) == .choices(["Lint", "Unit tests"]))
        draft = multi.toggling("Lint", in: draft)
        #expect(multi.answer(for: draft) == .choices(["Unit tests"]))
    }

    @Test func checkingNothingAnswersNoneUnlessAChoiceIsRequired() {
        #expect(multi.answer(for: multi.emptyDraft) == .choices([]))
        let required = UserQuestion(id: "q", question: "?", options: multi.options, multiSelect: true, required: true)
        #expect(required.answer(for: required.emptyDraft) == nil)
    }

    @Test func aMinimumNeedsThatManyChecksAndTextCantReplaceThem() {
        let question = UserQuestion(
            id: "q", question: "?", options: multi.options, multiSelect: true, required: true, minSelections: 2)
        var draft = question.toggling("Lint", in: question.emptyDraft)
        #expect(question.answer(for: draft) == nil)
        draft = question.toggling("Unit tests", in: draft)
        #expect(question.answer(for: draft) == .choices(["Lint", "Unit tests"]))
        #expect(question.answer(for: question.typing("all of them", in: question.emptyDraft)) == nil)
    }

    @Test func typingIsIgnoredWhenTheAgentTurnedItOff() {
        let question = UserQuestion(id: "q", question: "?", options: single.options, allowsCustomAnswer: false)
        let draft = question.typing("my own", in: question.emptyDraft)
        #expect(draft == question.emptyDraft)
        #expect(question.answer(for: draft) == nil)
    }

    @Test func startingTextIsSentAsIs() {
        let question = UserQuestion(id: "q", question: "Commit message?", initialAnswer: "fix: flaky test ")
        #expect(question.answer(for: question.emptyDraft) == .text("fix: flaky test "))
    }

    @Test func anOptionalQuestionWithoutOptionsCanBeLeftBlank() {
        let question = UserQuestion(id: "q", question: "Anything else?", required: false)
        #expect(question.answer(for: question.emptyDraft) == .text(""))
    }

    @Test func answersBecomeJSON() {
        #expect(QuestionAnswer.text("a").json == .string("a"))
        #expect(QuestionAnswer.choices(["a", "b"]).json == .array([.string("a"), .string("b")]))
    }
}

struct QuestionFormTests {
    private func request(_ questions: UserQuestion...) -> QuestionRequest {
        QuestionRequest(requestID: "req-1", questions: questions)
    }

    private let database = UserQuestion(
        id: "db", header: "Database", question: "Which database?",
        options: [.init(label: "Staging branch"), .init(label: "Fresh")])
    private let checks = UserQuestion(
        id: "checks", header: "Checks", question: "Which checks?",
        options: [.init(label: "Unit tests"), .init(label: "Lint")], multiSelect: true, required: true)
    private let notes = UserQuestion(id: "notes", header: "Notes", question: "Anything else?", required: false)

    @Test func oneQuestionSubmitsRightAway() {
        var form = QuestionForm(request(database))
        #expect(form.counter == nil)
        #expect(form.primaryTitle == "Submit answer")
        #expect(form.answers == nil)
        let picked = form.toggle(number: 2)
        #expect(picked)
        #expect(form.answers == ["db": .text("Fresh")])
        #expect(form.answersJSON == .object(["db": .string("Fresh")]))
        #expect(form.summary == "Fresh")
    }

    @Test func severalQuestionsPageInOrder() {
        var form = QuestionForm(request(database, checks, notes))
        #expect(form.counter == "1/3")
        #expect(form.primaryTitle == "Next question")
        form.next()
        #expect(form.index == 0, "Can't move on without an answer")

        form.toggle(number: 1)
        form.next()
        #expect(form.current?.id == "checks")
        #expect(form.counter == "2/3")
        #expect(!form.canAdvance)
        form.toggle(number: 2)
        form.toggle(number: 1)
        form.next()
        #expect(form.isLast)
        #expect(form.primaryTitle == "Submit answers")
        #expect(form.canAdvance, "Notes are optional")

        form.previous()
        #expect(form.current?.id == "checks")
        #expect(form.isSelected(checks.options[1]))
        // An optional question with no options sends empty text, as T3 Code does.
        #expect(
            form.answers == [
                "db": .text("Staging branch"), "checks": .choices(["Lint", "Unit tests"]), "notes": .text(""),
            ]
        )
        #expect(form.summary == "Staging branch\nLint, Unit tests")
    }

    @Test func typedAnswersAreKeptPerQuestion() {
        var form = QuestionForm(request(database, notes))
        form.type("Use the seed script")
        #expect(form.customAnswer == "Use the seed script")
        #expect(!form.isSelected(database.options[0]))
        form.next()
        #expect(form.customAnswer == "")
        form.type("Thanks")
        form.previous()
        #expect(form.customAnswer == "Use the seed script")
        #expect(form.answers == ["db": .text("Use the seed script"), "notes": .text("Thanks")])
    }

    @Test func numberKeysOnlyPickOptionsThatExist() {
        var form = QuestionForm(request(database))
        let zero = form.toggle(number: 0)
        let three = form.toggle(number: 3)
        #expect(!zero && !three)
        #expect(form.answers == nil)
    }
}

struct AgentNamesTests {
    @Test(arguments: [
        ("claude-opus-5-5", "Claude Opus 5.5"),
        ("claude-sonnet-4-5-20250929", "Claude Sonnet 4.5"),
        ("gpt-5.5", "GPT-5.5"),
        ("gpt-5.5-codex", "GPT-5.5 Codex"),
        ("o3", "O3"),
    ])
    func modelNamesReadNaturally(id: String, name: String) {
        #expect(AgentNames.model(id) == name)
    }

    @Test func agentNamesComeFromTheProvider() {
        #expect(AgentNames.agent(provider: "claudeAgent") == "Claude")
        #expect(AgentNames.agent(provider: "codex") == "Codex")
        #expect(AgentNames.agent(provider: "somethingNew") == "the agent")
        #expect(AgentNames.agent(provider: nil) == "the agent")
    }

    @Test func linksOpenTheThread() {
        #expect(
            T3Link.thread("thread-1", environmentID: "env-1")?.absoluteString == "t3code://threads/env-1/thread-1")
        #expect(
            T3Link.hostedThread("a b", environmentID: "env.1")?.absoluteString
                == "https://app.t3.codes/threads/env%2E1/a%20b")
    }

    @Test func answersNeedASignInAtTheThreadsLevel() {
        #expect(AccessLevel.readOnly.canAnswer(runtimeMode: "approval-required") == false)
        #expect(AccessLevel.full.canAnswer(runtimeMode: "full-access") == true)
        #expect(AccessLevel.partial.canAnswer(runtimeMode: "approval-required") == true)
        #expect(AccessLevel.partial.canAnswer(runtimeMode: "full-access") == false)
        #expect(AccessLevel.partial.canAnswer(runtimeMode: "auto") == nil)
    }

    @Test func refusalsAreReadFromT3CodesFailure() {
        let refused = ToolFailure(
            text: #"{"_tag":"OrchestratorMcpFailure","code":"runtime_mode_escalation_denied","message":"Too low."}"#)
        #expect(refused.code == "runtime_mode_escalation_denied")
        #expect(refused.message == "Too low.")
        #expect(refused.isAccessTooLow)

        let plain = ToolFailure(text: "The user-input request was already answered.")
        #expect(plain.code == nil)
        #expect(plain.message == "The user-input request was already answered.")
        #expect(!plain.isAccessTooLow)
        #expect(MCPError.toolFailed("x").toolFailure?.message == "x")
        #expect(MCPError.unreachable.toolFailure == nil)
    }

    @Test func threadListItemsCarryTheirDetails() throws {
        let json = """
            {"threadId": "t-1", "projectId": "p-1", "title": "Fix flaky test", "status": "running",
             "providerInstanceId": "claudeAgent", "model": "claude-opus-5-5", "runtimeMode": "full-access",
             "waitingForInput": true, "relationshipToParent": null}
            """
        let thread = try JSONDecoder().decode(ThreadSummary.self, from: Data(json.utf8))
        #expect(thread.projectID == "p-1")
        #expect(thread.providerInstanceID == "claudeAgent")
        #expect(thread.model == "claude-opus-5-5")
        #expect(thread.runtimeMode == "full-access")
    }
}
