import AppKit
import NotchFleetKit
import OSLog
import Observation

/// Where question cards get their questions and send answers. `FleetMonitor` in the app,
/// a sample in debug builds.
@MainActor
protocol QuestionSource: AnyObject {
    var machine: T3Credential? { get }
    var threads: [String: ThreadSummary] { get }
    func readQuestion(_ requestID: String, inThread threadID: String) async throws(MCPError) -> QuestionRequest
    func answer(_ requestID: String, inThread threadID: String, with answers: JSONValue) async throws(MCPError)
    func projectTitle(for threadID: String) async -> String?
}

extension FleetMonitor: QuestionSource {}

/// What the question card shows.
@MainActor
@Observable
final class QuestionCard {
    enum Phase: Equatable {
        /// No card.
        case hidden
        /// Options to pick, maybe a field to type in.
        case answering
        /// The answer is on its way.
        case sending
        /// The answer didn't go through. It's kept, with Retry.
        case notSent(reason: String)
        /// T3 Code won't take answers from this sign-in on this thread.
        case needsAccess(reason: String)
        /// The question couldn't be read, so it's answered in T3 Code.
        case unreadable
        /// A one-line confirmation under the notch.
        case confirmed(Confirmation)
    }

    enum Confirmation: Equatable {
        case sent(to: String)
        case answeredElsewhere
    }

    struct Header: Equatable {
        var machine = ""
        var title = ""
        var project: String?
        var model: String?
        var provider: String?
        var arrivedAt = Date.now

        var meta: String {
            [project, model].compactMap(\.self).joined(separator: " · ")
        }
    }

    var phase = Phase.hidden
    /// Whether the notch is grown out to the card. It folds back before `phase` goes to
    /// `hidden`, so the card keeps its content while it folds away.
    var isOpen = false
    var header = Header()
    var form: QuestionForm?
    /// Whether the answer field has the keyboard, so option shortcuts need ⌥.
    var isTyping = false
    /// Where the card hangs from. Set by the panel.
    var anchor = CardAnchor.fallback

    var isShowingCard: Bool {
        guard isOpen else { return false }
        switch phase {
        case .hidden, .confirmed: return false
        default: return true
        }
    }
}

/// Shows a card in the notch for each question an agent asks, one at a time, and sends the
/// answer back through T3 Code.
@MainActor
final class QuestionCardController {
    /// How long a confirmation stays before the next card or the notch comes back.
    private static let confirmationTime: Duration = .milliseconds(1500)
    /// How long Later hides a question.
    private static let laterInterval: TimeInterval = 5 * 60

    let card = QuestionCard()
    private let model: AppModel
    private let source: any QuestionSource
    private let log = Logger(subsystem: "app.notchfleet.NotchFleet", category: "questions")
    private lazy var panel = NotchCardPanelController(card: card, controller: self)

    /// The request on screen.
    private var item: AttentionItem?
    /// Requests hidden with Later or opened in T3 Code, until when.
    private var hiddenUntil: [String: Date] = [:]
    /// Project titles by thread, for headers.
    private var projects: [String: String] = [:]
    private var work: Task<Void, Never>?
    private var wakeUp: Task<Void, Never>?

    init(model: AppModel, source: any QuestionSource) {
        self.model = model
        self.source = source
        trackChanges { [weak self] in
            _ = model.fleet.attention
            _ = model.fleet.isPresenting
            // Outside the tracking pass, so only the queue is watched, not the card.
            Task { @MainActor in self?.update() }
        }
    }

    /// Whether a question waits that has no card on screen, for the menu.
    var hasHiddenQuestion: Bool {
        !card.isShowingCard && model.fleet.attention.items.contains { $0.kind == .question }
    }

    /// Shows waiting questions again, including ones hidden with Later.
    func showHiddenQuestions() {
        hiddenUntil = [:]
        update()
    }

    // MARK: Following the queue

    private func update() {
        let questions = model.fleet.attention.items.filter { $0.kind == .question }
        if let item {
            // The question went away without an answer from here: it was answered in T3
            // Code or on a phone, or its run ended.
            guard !questions.contains(where: { $0.id == item.id }) else { return }
            if !card.isOpen {
                // Its card hadn't opened yet, so there's nothing to confirm.
                work?.cancel()
                self.item = nil
            } else {
                switch card.phase {
                case .sending, .confirmed: break
                default: confirm(.answeredElsewhere)
                }
                return
            }
        }
        guard !model.fleet.isPresenting else { return }
        let now = Date.now
        hiddenUntil = hiddenUntil.filter { $0.value > now }
        scheduleWakeUp()
        if let next = questions.first(where: { hiddenUntil[$0.id] == nil }) {
            show(next)
        }
    }

    /// Checks again when the first hidden question is due back.
    private func scheduleWakeUp() {
        wakeUp?.cancel()
        guard let due = hiddenUntil.values.min() else { return }
        wakeUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, due.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }

    private func show(_ item: AttentionItem) {
        self.item = item
        work?.cancel()
        // A card that's folding away keeps its header until it's gone.
        if !card.isOpen { card.header = header(for: item) }
        card.isTyping = false
        work = Task { [weak self] in
            guard let self else { return }
            let request: QuestionRequest
            do throws(MCPError) {
                request = try await source.readQuestion(item.id, inThread: item.threadID)
            } catch {
                guard !Task.isCancelled, self.item == item else { return }
                log.error("Reading a question: \(String(describing: error), privacy: .public)")
                card.header = header(for: item, project: projects[item.threadID])
                if error.toolFailure?.isAccessTooLow == true {
                    open(.needsAccess(reason: accessReason(thread: source.threads[item.threadID])))
                } else {
                    open(.unreadable)
                }
                return
            }
            guard !Task.isCancelled, self.item == item else { return }
            // A question can arrive before the thread list has the thread.
            let thread = source.threads[item.threadID]
            card.header = header(for: item, project: projects[item.threadID])
            card.form = QuestionForm(request)
            if source.machine?.access.canAnswer(runtimeMode: thread?.runtimeMode) == false {
                open(.needsAccess(reason: accessReason(thread: thread)))
            } else {
                open(.answering)
            }
        }
        Task { [weak self] in
            guard let self, let project = await source.projectTitle(for: item.threadID) else { return }
            projects[item.threadID] = project
            if self.item == item, card.isOpen { card.header.project = project }
        }
    }

    private func header(for item: AttentionItem, project: String? = nil) -> QuestionCard.Header {
        let thread = source.threads[item.threadID]
        let title = thread?.title ?? ""
        return QuestionCard.Header(
            machine: source.machine?.machineName ?? "T3 Code",
            title: title.isEmpty ? "A thread" : title,
            project: project,
            model: thread?.model.map(AgentNames.model),
            provider: thread?.providerInstanceID,
            arrivedAt: item.arrivedAt
        )
    }

    private func open(_ phase: QuestionCard.Phase) {
        card.phase = phase
        card.isOpen = true
        model.cardStatus = .question
        panel.show()
    }

    // MARK: Actions

    /// Picks an option by its number key.
    func pick(number: Int) {
        guard card.phase == .answering else { return }
        card.form?.toggle(number: number)
    }

    /// The main button: the next question, or send.
    func primaryAction() {
        guard let form = card.form else { return }
        switch card.phase {
        case .answering:
            if !form.isLast {
                card.form?.next()
            } else if form.answersJSON != nil {
                send()
            }
        case .notSent:
            send()
        default:
            break
        }
    }

    func previous() {
        guard card.phase == .answering else { return }
        card.form?.previous()
    }

    /// Hides the card for a while. The question stays in the queue and comes back.
    func later() {
        guard let item, card.isShowingCard else { return }
        hiddenUntil[item.id] = Date.now.addingTimeInterval(Self.laterInterval)
        close()
    }

    /// Opens the thread in T3 Code and hides the card, since it's answered there.
    func openInT3Code() {
        guard let item else { return }
        T3CodeOpener.open(threadID: item.threadID, environmentID: source.machine?.machine?.environmentId)
        if card.isShowingCard {
            hiddenUntil[item.id] = Date.now.addingTimeInterval(Self.laterInterval)
            close()
        }
    }

    private func send() {
        guard let item, let answers = card.form?.answersJSON else { return }
        card.phase = .sending
        let agent = AgentNames.agent(provider: source.threads[item.threadID]?.providerInstanceID)
        let machine = card.header.machine
        work = Task { [weak self] in
            guard let self else { return }
            do throws(MCPError) {
                try await source.answer(item.id, inThread: item.threadID, with: answers)
                log.info("Sent an answer from the notch")
                guard self.item == item else { return }
                confirm(.sent(to: agent))
            } catch {
                guard self.item == item else { return }
                log.error("Sending an answer: \(String(describing: error), privacy: .public)")
                let failure = error.toolFailure
                if failure?.isAccessTooLow == true {
                    card.phase = .needsAccess(reason: accessReason(thread: source.threads[item.threadID]))
                } else if let message = failure?.message,
                    message.contains("already answered")
                        || message.contains("no longer pending") || message.contains("was not found")
                {
                    confirm(.answeredElsewhere)
                } else if failure != nil {
                    card.phase = .notSent(reason: "T3 Code didn't take your answer, so it wasn't sent. It's kept here.")
                } else {
                    card.phase = .notSent(
                        reason: "Couldn't reach \(machine), so your answer wasn't sent. It's kept here.")
                }
            }
        }
    }

    /// Folds the card into one line for a moment, then moves on.
    private func confirm(_ confirmation: QuestionCard.Confirmation) {
        work?.cancel()
        card.phase = .confirmed(confirmation)
        card.isOpen = true
        model.cardStatus =
            switch confirmation {
            case .sent: .done
            case .answeredElsewhere: nil
            }
        panel.show()
        work = Task { [weak self] in
            try? await Task.sleep(for: Self.confirmationTime)
            guard !Task.isCancelled, let self else { return }
            finish()
        }
    }

    /// Moves to the next question, or puts the notch back.
    private func finish() {
        item = nil
        card.form = nil
        let hasNext = model.fleet.attention.items.contains { $0.kind == .question && hiddenUntil[$0.id] == nil }
        if hasNext {
            update()
        } else {
            close()
        }
    }

    /// Folds the card back into the notch. It keeps its content while it folds, and lets
    /// go of it once the panel is gone, unless another card opened meanwhile.
    private func close() {
        work?.cancel()
        item = nil
        card.isOpen = false
        card.isTyping = false
        model.cardStatus = nil
        panel.hide { [card] in
            guard !card.isOpen else { return }
            card.phase = .hidden
            card.form = nil
        }
        update()
    }

    #if DEBUG
        /// Answers sample questions by itself, a step every `interval`, for checking the
        /// whole flow without clicking: picks the first option, then goes on.
        func autoplay(every interval: Duration = .milliseconds(1400)) {
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    guard let self, card.phase == .answering, let form = card.form, let question = form.current
                    else { continue }
                    if !question.options.isEmpty && !form.isSelected(question.options[0]) && !form.canAdvance {
                        pick(number: 1)
                    } else if question.multiSelect && !form.isSelected(question.options[0]) {
                        pick(number: 1)
                    } else {
                        primaryAction()
                    }
                }
            }
        }
    #endif

    private func accessReason(thread: ThreadSummary?) -> String {
        guard let machine = source.machine else { return "Answer this one in T3 Code." }
        let name = machine.machineName
        switch machine.access {
        case .readOnly:
            return "NotchFleet is signed in to \(name) with Read only access, so questions are answered in T3 Code."
        case .partial where thread?.runtimeMode == "full-access":
            return
                "This thread runs with Full access, and NotchFleet is signed in to \(name) with Partial access. Answer this one in T3 Code."
        default:
            return
                "T3 Code only takes answers from apps signed in at the thread's access level or higher. Answer this one in T3 Code."
        }
    }
}

/// Opens T3 Code at a thread.
enum T3CodeOpener {
    static func open(threadID: String, environmentID: String?) {
        let workspace = NSWorkspace.shared
        if let environmentID, let link = T3Link.thread(threadID, environmentID: environmentID),
            workspace.urlForApplication(toOpen: link) != nil
        {
            workspace.open(link)
        } else if let app = URL(string: "t3code://").flatMap(workspace.urlForApplication(toOpen:)) {
            workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else if let environmentID, let link = T3Link.hostedThread(threadID, environmentID: environmentID) {
            workspace.open(link)
        }
    }
}
