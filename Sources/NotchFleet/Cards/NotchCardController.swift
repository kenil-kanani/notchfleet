import AppKit
import NotchFleetKit
import OSLog
import Observation

/// Where notch cards get what's waiting and send answers. `FleetMonitor` in the app, a sample
/// in debug builds.
@MainActor
protocol CardSource: AnyObject {
    var machine: T3Credential? { get }
    var threads: [String: ThreadSummary] { get }
    func readQuestion(_ requestID: String, inThread threadID: String) async throws(MCPError) -> QuestionRequest
    func answer(_ requestID: String, inThread threadID: String, with answers: JSONValue) async throws(MCPError)
    /// What an approval or a wait asks for, if T3 Code says.
    func requestDetail(for item: AttentionItem) async -> RequestDetail?
    /// What a run ended with, if T3 Code says.
    func runDetail(for run: EndedRun) async -> RunDetail?
    func projectTitle(for threadID: String) async -> String?
    /// When a run under way started, if T3 Code says.
    func runStart(threadID: String, runID: String) async -> Date?
    /// Sends a message to a thread whose run finished. Returns once T3 Code has taken it.
    func sendFollowUp(_ draft: FollowUpDraft, toThread threadID: String) async throws(MCPError)
}

extension FleetMonitor: CardSource {}

/// What the notch card shows.
@MainActor
@Observable
final class NotchCard {
    enum Phase: Equatable {
        /// No card.
        case hidden
        /// An approval, a wait or a guest message, which is finished in T3 Code.
        case request(WaitingRequest)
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
        /// A run that finished or failed, for a few seconds.
        case result(RunCard)
        /// Every thread that's working or waiting on you, while the pointer is on Peek or
        /// the card.
        case fleet
    }

    enum Confirmation: Equatable {
        case sent(to: String)
        /// A reply from a Done card, which starts the agent's next turn.
        case messageSent(to: String)
        case answeredElsewhere
        /// An approval, wait or guest message that was dealt with in T3 Code.
        case handledInT3Code
    }

    /// A request that NotchFleet shows but T3 Code finishes.
    struct WaitingRequest: Equatable {
        var kind: AttentionItem.Kind
        var detail: RequestDetail?
        /// The agent that asked, like Claude.
        var agent: String
        /// The guest who sent the message.
        var askedBy: String?
    }

    /// A run that ended by itself.
    struct RunCard: Equatable {
        var result: FleetState.RunResult
        var detail: RunDetail?
    }

    /// A reply to a finished run, typed on its card.
    struct FollowUp: Equatable {
        enum Status: Equatable {
            case editing
            case sending
            /// It didn't go through. The message is kept, with Retry.
            case notSent(reason: String)
        }

        var draft = FollowUpDraft()
        var status = Status.editing
        /// Who it goes to, like Claude.
        var agent: String

        /// Whether it's being typed, sent or retried, so the card should stay.
        var isUnderWay: Bool { draft.message != nil || status != .editing }
    }

    struct Header: Equatable {
        /// What the status at the top says.
        enum Status: Equatable {
            case request(AttentionItem.Kind)
            case finished
            case failed
        }

        var status = Status.request(.question)
        var machine = ""
        var title = ""
        var project: String?
        var model: String?
        var provider: String?
        /// How long the run took, for results.
        var runTime: String?
        var arrivedAt = Date.now

        var meta: String {
            [project, model, runTime].compactMap(\.self).joined(separator: " · ")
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
    /// How long a result stays. It stops while the pointer is on the card.
    var countdown: Countdown?
    /// The reply field on a Done card. Nil when this sign-in can't message the thread.
    var followUp: FollowUp?
    /// The fleet view's rows.
    var fleet = FleetOverview()
    /// Why the fleet view can't be trusted right now, like "Can't reach T3 Code".
    var fleetNote: String?
    /// When each run in the fleet view started, by run ID.
    var runStarts: [String: Date] = [:]
    /// Project titles by thread, for the fleet view's rows.
    var projects: [String: String] = [:]

    var isShowingCard: Bool {
        guard isOpen else { return false }
        switch phase {
        case .hidden, .confirmed: return false
        default: return true
        }
    }
}

/// Shows a card in the notch for each thing an agent waits on you for, one at a time, oldest
/// first. Questions are answered right there; approvals, waits and guest messages show what
/// they ask and open the thread in T3 Code, the only place they can be finished. Runs that
/// finish or fail get a short card once nothing waits on you.
@MainActor
final class NotchCardController {
    /// How long a confirmation stays before the next card or the notch comes back.
    private static let confirmationTime: Duration = .milliseconds(1500)
    /// How long Later hides a question.
    private static let laterInterval: TimeInterval = 5 * 60
    /// How long a result stays. A failure stays longer, since the agent has stopped.
    private static let finishedTime: TimeInterval = 4
    private static let failedTime: TimeInterval = 8
    /// How long the pointer rests on Peek before the fleet view opens, so passing over it on
    /// the way to the menu bar doesn't.
    private static let fleetHoverDelay: Duration = .milliseconds(250)
    /// How long the pointer can be off Peek and the card before the fleet view folds away,
    /// so moving from one to the other doesn't close it.
    private static let fleetLeaveDelay: Duration = .milliseconds(350)

    let card = NotchCard()
    private let model: AppModel
    private let source: any CardSource
    private let log = Logger(subsystem: "app.notchfleet.NotchFleet", category: "questions")
    private lazy var panel = NotchCardPanelController(card: card, controller: self)

    /// The request on screen.
    private var item: AttentionItem?
    /// The result on screen.
    private var run: EndedRun?
    /// Puts the result away when its countdown ends.
    private var countdownEnd: Task<Void, Never>?
    /// Requests hidden with Later or opened in T3 Code, until when.
    private var hiddenUntil: [String: Date] = [:]
    /// Project titles by thread, for headers.
    private var projects: [String: String] = [:]
    private var work: Task<Void, Never>?
    private var wakeUp: Task<Void, Never>?
    /// Where the pointer is, for opening and folding the fleet view.
    private var pointerOnPeek = false
    private var pointerOnCard = false
    /// Whether the pointer has been on Peek or the fleet view since it opened. Until then,
    /// like after a click from VoiceOver, it stays until it's dismissed.
    private var fleetHadPointer = false
    private var fleetOpening: Task<Void, Never>?
    private var fleetClosing: Task<Void, Never>?
    /// Runs and threads the fleet view already asked about.
    private var askedRunStarts: Set<String> = []
    private var askedProjects: Set<String> = []

    init(model: AppModel, source: any CardSource) {
        self.model = model
        self.source = source
        trackChanges { [weak self] in
            _ = model.fleet.attention
            _ = model.endedRuns
            _ = model.fleet.isPresenting
            // Outside the tracking pass, so only the queue is watched, not the card.
            Task { @MainActor in self?.update() }
        }
        trackChanges { [weak self] in
            _ = model.activeThreads
            _ = model.fleet
            Task { @MainActor in self?.refreshFleet() }
        }
    }

    /// Whether something waits that has no card on screen, for the menu.
    var hasHiddenRequest: Bool {
        item == nil && !model.fleet.attention.isEmpty
    }

    /// Shows waiting requests again, including ones hidden with Later.
    func showHiddenRequests() {
        hiddenUntil = [:]
        update()
    }

    // MARK: Following the queue

    private func update() {
        let requests = model.fleet.attention.items
        if let item {
            // The request went away without an answer from here: it was handled in T3 Code
            // or on a phone, or its run ended.
            guard !requests.contains(where: { $0.id == item.id }) else { return }
            if !card.isOpen {
                // Its card hadn't opened yet, so there's nothing to confirm.
                work?.cancel()
                self.item = nil
            } else {
                switch card.phase {
                case .sending, .confirmed: break
                case .request: confirm(.handledInT3Code)
                default: confirm(.answeredElsewhere)
                }
                return
            }
        }
        if card.phase == .fleet {
            // Anything that needs you takes the notch from the fleet view. Results wait until
            // it folds away, since they'd only interrupt.
            let now = Date.now
            let needsYou = requests.contains { hiddenUntil[$0.id].map { $0 <= now } ?? true }
            if card.isOpen, needsYou || model.fleet.isPresenting { close() }
            return
        }
        // The next card opens fresh from the notch once this one has folded away.
        guard !model.fleet.isPresenting, !isFolding else { return }
        let now = Date.now
        hiddenUntil = hiddenUntil.filter { $0.value > now }
        scheduleWakeUp()
        let next = requests.first { hiddenUntil[$0.id] == nil }
        if run != nil {
            // A result makes way for anything that needs you, unless you're replying to it.
            if next != nil, !isReplying { close() }
            return
        }
        if let next {
            show(next)
        } else if let ended = takeEndedRun(at: now) {
            showResult(ended)
        }
    }

    /// Takes the next result to show, and saves the queue only if that changed it.
    ///
    /// Every write to the queue calls `update()` again, even one that changes nothing, so
    /// taking from it in place would keep calling `update()` while the queue sits empty.
    private func takeEndedRun(at now: Date) -> EndedRun? {
        var runs = model.endedRuns
        let ended = runs.next(at: now)
        if runs != model.endedRuns { model.endedRuns = runs }
        return ended
    }

    /// Whether the card is on its way back into the notch.
    private var isFolding: Bool { !card.isOpen && card.phase != .hidden }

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
        guard item.kind == .question else {
            showRequest(item)
            return
        }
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
        fetchProject(for: item.threadID)
    }

    private func fetchProject(for threadID: String) {
        Task { [weak self] in
            guard let self, let project = await source.projectTitle(for: threadID) else { return }
            projects[threadID] = project
            card.projects[threadID] = project
            if (item?.threadID ?? run?.threadID) == threadID, card.isOpen { card.header.project = project }
        }
    }

    /// Reads what an approval or a wait asks for, then opens its card. A guest's message
    /// isn't readable from outside T3 Code, so its card says who sent it.
    private func showRequest(_ item: AttentionItem) {
        work = Task { [weak self] in
            guard let self else { return }
            let detail = item.kind == .guestRequest ? nil : await source.requestDetail(for: item)
            guard !Task.isCancelled, self.item == item else { return }
            card.header = header(for: item, project: projects[item.threadID])
            card.form = nil
            let agent = AgentNames.agent(provider: source.threads[item.threadID]?.providerInstanceID)
            open(
                .request(
                    NotchCard.WaitingRequest(kind: item.kind, detail: detail, agent: agent, askedBy: item.askedBy)))
        }
        fetchProject(for: item.threadID)
    }

    /// Reads what a run ended with, then shows it for a few seconds.
    private func showResult(_ ended: EndedRun) {
        run = ended
        work?.cancel()
        card.isTyping = false
        work = Task { [weak self] in
            guard let self else { return }
            let detail = await source.runDetail(for: ended)
            guard !Task.isCancelled, run == ended else { return }
            var header = header(
                threadID: ended.threadID, status: ended.result == .failed ? .failed : .finished,
                at: ended.endedAt, project: projects[ended.threadID], thread: ended.thread)
            if let duration = detail?.duration {
                let time = RunTime.text(for: duration)
                header.runTime = ended.result == .failed ? "stopped after \(time)" : time
            }
            card.header = header
            card.form = nil
            card.followUp = followUp(for: ended)
            open(.result(NotchCard.RunCard(result: ended.result, detail: detail)))
            card.countdown = Countdown(
                total: ended.result == .failed ? Self.failedTime : Self.finishedTime, startingAt: .now)
            scheduleCountdownEnd()
        }
        fetchProject(for: ended.threadID)
    }

    private func scheduleCountdownEnd() {
        countdownEnd?.cancel()
        guard let countdown = card.countdown, countdown.isRunning else { return }
        let left = countdown.remaining(at: .now)
        countdownEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled, let self, run != nil else { return }
            close()
        }
    }

    private func header(for item: AttentionItem, project: String? = nil) -> NotchCard.Header {
        header(threadID: item.threadID, status: .request(item.kind), at: item.arrivedAt, project: project)
    }

    private func header(
        threadID: String, status: NotchCard.Header.Status, at date: Date, project: String?,
        thread fallback: ThreadSummary? = nil
    ) -> NotchCard.Header {
        let thread = source.threads[threadID] ?? fallback
        let title = thread?.title ?? ""
        return NotchCard.Header(
            status: status,
            machine: source.machine?.machineName ?? "T3 Code",
            title: title.isEmpty ? "A thread" : title,
            project: project,
            model: thread?.model.map(AgentNames.model),
            provider: thread?.providerInstanceID,
            arrivedAt: date
        )
    }

    private func open(_ phase: NotchCard.Phase) {
        card.phase = phase
        card.isOpen = true
        model.cardStatus =
            switch phase {
            case .result(let run): run.result == .failed ? .failed : .done
            // Peek keeps showing how things are going.
            case .fleet: nil
            default: item?.kind.peekStatus ?? .question
            }
        panel.show()
    }

    // MARK: Fleet view

    /// The pointer came onto Peek or left it. Resting on it opens the fleet view.
    func peekHovered(_ isHovering: Bool) {
        if model.isPeekHovered != isHovering { model.isPeekHovered = isHovering }
        pointerOnPeek = isHovering
        fleetOpening?.cancel()
        guard isHovering else {
            pointerMoved()
            return
        }
        fleetClosing?.cancel()
        fleetHadPointer = true
        let isFleetOpen = card.phase == .fleet && card.isOpen
        guard canShowFleet, !isFleetOpen else { return }
        fleetOpening = Task { [weak self] in
            try? await Task.sleep(for: Self.fleetHoverDelay)
            guard !Task.isCancelled, let self, pointerOnPeek, canShowFleet else { return }
            showFleet()
        }
    }

    /// Clicking Peek opens the fleet view right away, or folds it.
    func peekClicked() {
        fleetOpening?.cancel()
        if card.phase == .fleet, card.isOpen {
            close()
        } else if canShowFleet {
            showFleet()
        }
    }

    /// The pointer came onto the fleet view or left it.
    func fleetHovered(_ isHovering: Bool) {
        pointerOnCard = isHovering
        pointerMoved()
    }

    /// Opens a thread from the fleet view in T3 Code.
    func openThread(_ threadID: String) {
        T3CodeOpener.open(threadID: threadID, environmentID: source.machine?.machine?.environmentId)
        if card.phase == .fleet { close() }
    }

    /// The fleet view opens only when the notch has nothing else to show, or again while
    /// it's folding away.
    private var canShowFleet: Bool {
        guard item == nil, run == nil, !model.fleet.isPresenting else { return false }
        return card.phase == .hidden || card.phase == .fleet
    }

    private func showFleet() {
        work?.cancel()
        fleetClosing?.cancel()
        card.isTyping = false
        card.form = nil
        card.countdown = nil
        card.header = NotchCard.Header(machine: source.machine?.machineName ?? "T3 Code")
        // Projects that couldn't be named last time get another try.
        askedProjects = askedProjects.filter { card.projects[$0] != nil }
        fleetHadPointer = pointerOnPeek
        open(.fleet)
        refreshFleet()
    }

    /// Folds the fleet view once the pointer has left both Peek and the card for a moment.
    private func pointerMoved() {
        fleetClosing?.cancel()
        if pointerOnPeek || pointerOnCard { fleetHadPointer = true }
        guard card.phase == .fleet, card.isOpen, fleetHadPointer, !pointerOnPeek, !pointerOnCard else { return }
        fleetClosing = Task { [weak self] in
            try? await Task.sleep(for: Self.fleetLeaveDelay)
            guard !Task.isCancelled, let self, card.phase == .fleet, !pointerOnPeek, !pointerOnCard else { return }
            close()
        }
    }

    /// Keeps the fleet view's rows in step with the thread list while it's open.
    private func refreshFleet() {
        guard card.phase == .fleet else { return }
        let overview = FleetOverview(threads: model.activeThreads, attention: model.fleet.attention)
        if card.fleet != overview { card.fleet = overview }
        let note: String? =
            switch model.fleet.connection {
            case .connected, .signInEnding, .limited: nil
            default: Peek.overallStatus(for: model.fleet).summary
            }
        if card.fleetNote != note { card.fleetNote = note }

        let liveRuns = Set(overview.rows.compactMap(\.runID))
        askedRunStarts.formIntersection(liveRuns)
        let runStarts = card.runStarts.filter { liveRuns.contains($0.key) }
        if runStarts.count != card.runStarts.count { card.runStarts = runStarts }
        for row in overview.visibleRows {
            if let runID = row.runID, askedRunStarts.insert(runID).inserted {
                Task { [weak self] in
                    guard let self, let start = await source.runStart(threadID: row.threadID, runID: runID) else {
                        return
                    }
                    card.runStarts[runID] = start
                }
            }
            if card.projects[row.threadID] == nil, askedProjects.insert(row.threadID).inserted {
                fetchProject(for: row.threadID)
            }
        }
    }

    // MARK: Actions

    /// Picks an option by its number key.
    func pick(number: Int) {
        guard card.phase == .answering else { return }
        card.form?.toggle(number: number)
    }

    /// The main button: the next question, send, or open T3 Code for what's finished there.
    func primaryAction() {
        // Return in the reply field sends it, and never opens T3 Code by surprise.
        if case .result = card.phase, let followUp = card.followUp, card.isTyping || followUp.draft.message != nil {
            sendFollowUp()
            return
        }
        switch card.phase {
        case .request, .needsAccess, .unreadable, .result:
            openInT3Code()
            return
        default:
            break
        }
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

    /// Esc: Later for a request, and away for a result or the fleet view.
    func dismiss() {
        if card.phase == .fleet {
            close()
        } else if run != nil {
            markResultSeen()
            close()
        } else {
            later()
        }
    }

    /// Dismissing or opening a failure means you've seen it, so Peek stops wincing. A card
    /// that leaves on its own might not have been seen, so Peek keeps it.
    private func markResultSeen() {
        if run?.result == .failed, model.fleet.unseenResult == .failed { model.fleet.unseenResult = nil }
    }

    /// Holds a result on screen while the pointer is on it, so it can be read to the end.
    func hover(_ isHovering: Bool) {
        pointerOnCard = isHovering
        guard run != nil, card.countdown != nil else { return }
        if isHovering {
            card.countdown?.pause(at: .now)
            countdownEnd?.cancel()
        } else {
            card.countdown?.resume(at: .now)
            scheduleCountdownEnd()
        }
    }

    // MARK: Replying to a finished run

    /// The reply field for a finished run, when this sign-in may message its thread. A
    /// failed run is left to T3 Code, where the error can be read in full.
    private func followUp(for ended: EndedRun) -> NotchCard.FollowUp? {
        guard ended.result == .finished, let machine = source.machine else { return nil }
        let thread = source.threads[ended.threadID] ?? ended.thread
        // When only T3 Code can tell, offer it, and T3 Code says if it won't take it.
        guard machine.access.canAnswer(runtimeMode: thread?.runtimeMode) != false else { return nil }
        return NotchCard.FollowUp(agent: AgentNames.agent(provider: thread?.providerInstanceID))
    }

    /// Whether a reply is being typed or sent, so the card stays until it's done.
    private var isReplying: Bool {
        guard let followUp = card.followUp else { return false }
        return card.isTyping || followUp.isUnderWay
    }

    /// The reply field took the keyboard. The card stays until the reply is sent or the
    /// card is dismissed.
    func startFollowUp() {
        guard run != nil, card.followUp != nil else { return }
        countdownEnd?.cancel()
        card.countdown = nil
    }

    /// The reply field gave the keyboard back. With nothing typed, the card goes back to
    /// leaving on its own, and makes way for anything that waited behind it.
    func endFollowUp() {
        guard run != nil, let followUp = card.followUp, !followUp.isUnderWay else { return }
        var countdown = Countdown(total: Self.finishedTime, startingAt: .now)
        // Still held while the pointer is on the card.
        if pointerOnCard { countdown.pause(at: .now) }
        card.countdown = countdown
        scheduleCountdownEnd()
        update()
    }

    /// Sends the reply as the thread's next turn.
    func sendFollowUp() {
        guard let run, var followUp = card.followUp, followUp.status != .sending, followUp.draft.message != nil
        else { return }
        followUp.status = .sending
        card.followUp = followUp
        let draft = followUp.draft
        let machine = card.header.machine
        work = Task { [weak self] in
            guard let self else { return }
            do throws(MCPError) {
                try await source.sendFollowUp(draft, toThread: run.threadID)
                log.info("Sent a reply from the notch")
                guard self.run == run else { return }
                card.isTyping = false
                // Sent, so nothing holds the card any more.
                card.followUp = nil
                confirm(.messageSent(to: followUp.agent))
            } catch {
                guard self.run == run else { return }
                log.error("Sending a reply: \(String(describing: error), privacy: .public)")
                let failure = error.toolFailure
                let reason =
                    if failure?.isAccessTooLow == true {
                        "T3 Code only takes messages from apps signed in at the thread's access level or higher. Reply in T3 Code."
                    } else if failure != nil {
                        "T3 Code didn't take your message, so it wasn't sent. It's kept here."
                    } else {
                        "Couldn't reach \(machine), so your message wasn't sent. It's kept here."
                    }
                card.followUp?.status = .notSent(reason: reason)
            }
        }
    }

    /// Opens the thread in T3 Code and hides the card, since it's answered there.
    func openInT3Code() {
        guard let threadID = item?.threadID ?? run?.threadID else { return }
        T3CodeOpener.open(threadID: threadID, environmentID: source.machine?.machine?.environmentId)
        markResultSeen()
        guard card.isShowingCard else { return }
        if let item { hiddenUntil[item.id] = Date.now.addingTimeInterval(Self.laterInterval) }
        close()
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
                // Real answers only, not the samples in debug builds.
                if source is FleetMonitor { model.preferences.answersFromNotch += 1 }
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
    private func confirm(_ confirmation: NotchCard.Confirmation) {
        work?.cancel()
        card.phase = .confirmed(confirmation)
        card.isOpen = true
        model.cardStatus =
            switch confirmation {
            case .sent, .messageSent: .done
            case .answeredElsewhere, .handledInT3Code: nil
            }
        panel.show()
        work = Task { [weak self] in
            try? await Task.sleep(for: Self.confirmationTime)
            guard !Task.isCancelled, let self else { return }
            finish()
        }
    }

    /// Moves to the next request, or puts the notch back.
    private func finish() {
        item = nil
        card.form = nil
        let hasNext = model.fleet.attention.items.contains { hiddenUntil[$0.id] == nil }
        if hasNext {
            update()
        } else {
            close()
        }
    }

    /// Folds the card back into the notch. It keeps its content while it folds, and lets
    /// go of it once the panel is gone. Then the next request, if any, opens fresh.
    private func close() {
        work?.cancel()
        countdownEnd?.cancel()
        fleetOpening?.cancel()
        fleetClosing?.cancel()
        // The folding card lets clicks through, so it won't hear the pointer leave.
        pointerOnCard = false
        item = nil
        run = nil
        card.isOpen = false
        card.isTyping = false
        model.cardStatus = nil
        panel.hide { [weak self, card] in
            guard !card.isOpen else { return }
            card.phase = .hidden
            card.form = nil
            card.countdown = nil
            card.followUp = nil
            self?.update()
        }
    }

    #if DEBUG
        /// Goes through sample cards by itself, a step every `interval`, for checking the
        /// whole flow without clicking: picks the first option and goes on, and puts off
        /// requests that are finished in T3 Code with Later.
        func autoplay(every interval: Duration = .milliseconds(1400)) {
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    if let self, case .request = card.phase, card.isOpen {
                        later()
                        continue
                    }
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
