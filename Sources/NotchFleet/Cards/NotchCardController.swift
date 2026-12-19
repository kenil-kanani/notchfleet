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
    /// Sends a message to a thread as its next turn. Returns once T3 Code has taken it.
    func sendFollowUp(_ draft: FollowUpDraft, toThread threadID: String) async throws(MCPError)
    /// What a thread's newest run is doing or did.
    func threadActivity(threadID: String) async throws(MCPError) -> ThreadActivity
    /// Stops a thread's run. Returns once T3 Code has taken it.
    func stopRun(threadID: String, runID: String?) async throws(MCPError)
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
        /// Every thread that's working or waiting on you, and runs ready for review, while the
        /// pointer is on Peek or the card.
        case fleet
        /// One thread from the fleet view up close: what its run is doing or did, with Reply
        /// and Stop.
        case detail
    }

    enum Confirmation: Equatable {
        case sent(to: String)
        /// A reply from a Done card, which starts the agent's next turn.
        case messageSent(to: String)
        /// A message for a thread that's working, which waits for its turn to end.
        case messageQueued(for: String)
        /// A run stopped from the notch.
        case stopped(String)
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

    /// One thread up close, opened from the fleet view.
    struct ThreadDetail: Equatable {
        enum Stop: Equatable {
            case idle
            /// Stop was clicked once. Clicking again stops the run.
            case confirming
            case stopping
            /// T3 Code didn't stop it.
            case notStopped(reason: String)
        }

        var row: FleetRow
        /// Nil until the thread has been read.
        var activity: ThreadActivity?
        /// Why the thread couldn't be read.
        var readError: String?
        /// Steps opened to show their output.
        var expanded: Set<String> = []
        var stop = Stop.idle
        /// Whether this sign-in may message and stop the thread. When only T3 Code can tell,
        /// it's offered, and T3 Code says if it won't.
        var canAct = false
        /// The reply field. Nil when this sign-in can't message the thread.
        var reply: FollowUp?

        /// Whether a reply or a stop is under way, so the view stays while the pointer is away.
        var isBusy: Bool { reply?.isUnderWay == true || stop == .confirming || stop == .stopping }

        /// Whether Stop is offered: a run is under way and this sign-in may stop it.
        var canStop: Bool { canAct && (row.state == .working || row.state == .starting) }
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
    /// The thread opened from the fleet view.
    var detail: ThreadDetail?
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
    /// How often an open thread is read again while its run is under way.
    private static let detailRefresh: Duration = .seconds(3)
    /// How long a first click on Stop waits for the second.
    private static let stopConfirmTime: Duration = .seconds(4)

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
    /// Reads the open thread, again and again while its run is under way.
    private var detailLoader: Task<Void, Never>?
    /// Puts Stop back if the second click doesn't come.
    private var stopReset: Task<Void, Never>?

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
            _ = model.reviewList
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
        if isFleetLike {
            // Anything that needs you takes the notch from the fleet view, unless you're in the
            // middle of a reply or a stop there. Results wait until it folds away, since
            // they'd only interrupt.
            let now = Date.now
            let needsYou = requests.contains { hiddenUntil[$0.id].map { $0 <= now } ?? true }
            if card.isOpen, needsYou || model.fleet.isPresenting, !isDetailBusy { close() }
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
            case .fleet, .detail: nil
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
        let isFleetOpen = isFleetLike && card.isOpen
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
        if isFleetLike, card.isOpen {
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

    /// A row in the fleet view was clicked. Something that needs you opens its card, and
    /// anything else opens up close in the notch.
    func selectRow(_ row: FleetRow) {
        if row.state.needsYou {
            showRequest(inThread: row.threadID)
        } else {
            showDetail(row)
        }
    }

    /// Opens a thread from the fleet view in T3 Code.
    func openThread(_ row: FleetRow) {
        T3CodeOpener.open(threadID: row.threadID, environmentID: source.machine?.machine?.environmentId)
        markReviewed(row.threadID)
        if isFleetLike { close() }
    }

    /// Takes a run out of Ready for review without opening it.
    func clearReview(_ row: FleetRow) {
        markReviewed(row.threadID)
    }

    /// Empties Ready for review. Their cards won't show either.
    func clearReview() {
        guard !model.reviewList.isEmpty else { return }
        for ended in model.reviewList.runs where model.endedRuns.contains(threadID: ended.threadID) {
            model.endedRuns.remove(threadID: ended.threadID)
        }
        model.reviewList.removeAll()
        if model.fleet.unseenResult == .failed { model.fleet.unseenResult = nil }
    }

    /// You've looked at a thread's ended run, so it leaves Ready for review, its card won't
    /// show, and Peek stops wincing if it failed. Each is saved only if it changes, since
    /// this runs while the fleet view follows them.
    private func markReviewed(_ threadID: String) {
        if model.endedRuns.contains(threadID: threadID) { model.endedRuns.remove(threadID: threadID) }
        guard let ended = model.reviewList.runs.first(where: { $0.threadID == threadID }) else { return }
        model.reviewList.remove(threadID: threadID)
        if ended.result == .failed, model.fleet.unseenResult == .failed { model.fleet.unseenResult = nil }
    }

    /// Shows a request's card again, even one put off with Later. When none is in the queue
    /// yet, the thread opens in T3 Code.
    private func showRequest(inThread threadID: String) {
        guard let request = model.fleet.attention.items.first(where: { $0.threadID == threadID }) else {
            T3CodeOpener.open(threadID: threadID, environmentID: source.machine?.machine?.environmentId)
            close()
            return
        }
        hiddenUntil[request.id] = nil
        // The fleet view folds away, and the card opens fresh from the notch.
        close()
    }

    /// Whether the fleet view, or a thread opened from it, is in the notch.
    private var isFleetLike: Bool { card.phase == .fleet || card.phase == .detail }

    /// Whether a reply or a stop is under way in the thread view, so it stays.
    private var isDetailBusy: Bool {
        card.phase == .detail && (card.isTyping || card.detail?.isBusy == true)
    }

    /// The fleet view opens only when the notch has nothing else to show, or again while
    /// it's folding away.
    private var canShowFleet: Bool {
        guard item == nil, run == nil, !model.fleet.isPresenting else { return false }
        return card.phase == .hidden || isFleetLike
    }

    private func showFleet() {
        work?.cancel()
        fleetClosing?.cancel()
        detailLoader?.cancel()
        stopReset?.cancel()
        card.isTyping = false
        card.form = nil
        card.countdown = nil
        card.header = NotchCard.Header(machine: source.machine?.machineName ?? "T3 Code")
        // Projects that couldn't be named last time get another try.
        askedProjects = askedProjects.filter { card.projects[$0] != nil }
        // Back from a thread, the pointer is already on the card.
        fleetHadPointer = pointerOnPeek || pointerOnCard
        open(.fleet)
        refreshFleet()
    }

    /// Folds the fleet view once the pointer has left both Peek and the card for a moment.
    private func pointerMoved() {
        fleetClosing?.cancel()
        if pointerOnPeek || pointerOnCard { fleetHadPointer = true }
        guard isFleetLike, card.isOpen, fleetHadPointer, !pointerOnPeek, !pointerOnCard, !isDetailBusy else {
            return
        }
        fleetClosing = Task { [weak self] in
            try? await Task.sleep(for: Self.fleetLeaveDelay)
            guard !Task.isCancelled, let self, isFleetLike, !pointerOnPeek, !pointerOnCard, !isDetailBusy else {
                return
            }
            close()
        }
    }

    /// Keeps the fleet view's rows, and the open thread's, in step with the thread list.
    private func refreshFleet() {
        guard isFleetLike else { return }
        let overview = FleetOverview(
            threads: model.activeThreads, attention: model.fleet.attention, review: model.reviewList.runs)
        if card.fleet != overview { card.fleet = overview }
        if let detail = card.detail, card.phase == .detail,
            let row = overview.rows.first(where: { $0.threadID == detail.row.threadID }), row != detail.row
        {
            card.detail?.row = row
            // Watching a run end is looking at it.
            if row.state.isEnded, !detail.row.state.isEnded { markReviewed(row.threadID) }
        }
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
        if card.phase == .detail {
            if let reply = card.detail?.reply, card.isTyping || reply.draft.message != nil { sendDetailReply() }
            return
        }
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

    /// Esc: Later for a request, back to the fleet from a thread, and away for a result or the
    /// fleet view.
    func dismiss() {
        if card.phase == .fleet {
            close()
        } else if card.phase == .detail {
            backToFleet()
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
        guard let run else { return }
        markReviewed(run.threadID)
        if run.result == .failed, model.fleet.unseenResult == .failed { model.fleet.unseenResult = nil }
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
                markReviewed(run.threadID)
                guard self.run == run else { return }
                card.isTyping = false
                // Sent, so nothing holds the card any more.
                card.followUp = nil
                confirm(.messageSent(to: followUp.agent))
            } catch {
                guard self.run == run else { return }
                log.error("Sending a reply: \(String(describing: error), privacy: .public)")
                card.followUp?.status = .notSent(reason: Self.replyFailure(error, machine: machine))
            }
        }
    }

    /// Why a reply wasn't sent, for the card.
    private static func replyFailure(_ error: MCPError, machine: String) -> String {
        let failure = error.toolFailure
        if failure?.isAccessTooLow == true {
            return
                "T3 Code only takes messages from apps signed in at the thread's access level or higher. Reply in T3 Code."
        } else if failure != nil {
            return "T3 Code didn't take your message, so it wasn't sent. It's kept here."
        }
        return "Couldn't reach \(machine), so your message wasn't sent. It's kept here."
    }

    // MARK: A thread up close

    /// Opens a thread up close: what its run is doing or did, with Reply and Stop.
    private func showDetail(_ row: FleetRow) {
        detailLoader?.cancel()
        stopReset?.cancel()
        fleetClosing?.cancel()
        work?.cancel()
        card.isTyping = false
        let thread = source.threads[row.threadID]
        let canAct =
            source.machine?.access.canAnswer(runtimeMode: row.runtimeMode ?? thread?.runtimeMode) != false
            && source.machine != nil
        card.detail = NotchCard.ThreadDetail(
            row: row, canAct: canAct,
            reply: canAct ? NotchCard.FollowUp(agent: AgentNames.agent(provider: row.providerInstanceID)) : nil)
        // Opening an ended run is reviewing it.
        if row.state.isEnded { markReviewed(row.threadID) }
        open(.detail)
        loadDetail()
    }

    /// Goes back from a thread to the fleet view.
    func backToFleet() {
        guard card.phase == .detail else { return }
        showFleet()
    }

    /// Reads the open thread now, and again every few seconds while its run is under way.
    private func loadDetail() {
        guard let threadID = card.detail?.row.threadID else { return }
        detailLoader?.cancel()
        detailLoader = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, card.phase == .detail, card.detail?.row.threadID == threadID else { return }
                do throws(MCPError) {
                    let activity = try await source.threadActivity(threadID: threadID)
                    guard !Task.isCancelled, card.detail?.row.threadID == threadID else { return }
                    if card.detail?.activity != activity { card.detail?.activity = activity }
                    if card.detail?.readError != nil { card.detail?.readError = nil }
                } catch {
                    guard !Task.isCancelled, card.detail?.row.threadID == threadID else { return }
                    log.error("Reading a thread: \(String(describing: error), privacy: .public)")
                    if card.detail?.activity == nil {
                        card.detail?.readError = "NotchFleet couldn't read this thread. Open it in T3 Code."
                    }
                }
                // An ended run won't change, so it's read once more after it ends, then left.
                guard card.detail?.row.state.isEnded == false else { return }
                try? await Task.sleep(for: Self.detailRefresh)
            }
        }
    }

    /// Shows or hides a step's output.
    func toggleStep(_ id: String) {
        guard card.phase == .detail, card.detail != nil else { return }
        if card.detail?.expanded.contains(id) == true {
            card.detail?.expanded.remove(id)
        } else {
            card.detail?.expanded.insert(id)
        }
    }

    /// The reply field took or gave back the keyboard. With nothing typed, the view goes back
    /// to folding when the pointer leaves, and makes way for anything that waited.
    func detailTypingChanged(_ isTyping: Bool) {
        card.isTyping = isTyping
        guard !isTyping else {
            fleetClosing?.cancel()
            return
        }
        pointerMoved()
        update()
    }

    /// Sends the reply as the thread's next turn. While a run is under way, it waits for the
    /// run to end instead of steering it.
    func sendDetailReply() {
        guard card.phase == .detail, let detail = card.detail, var reply = detail.reply, reply.status != .sending,
            reply.draft.message != nil
        else { return }
        reply.status = .sending
        card.detail?.reply = reply
        let row = detail.row
        let draft = reply.draft
        let agent = reply.agent
        let machine = source.machine?.machineName ?? "T3 Code"
        work = Task { [weak self] in
            guard let self else { return }
            do throws(MCPError) {
                try await source.sendFollowUp(draft, toThread: row.threadID)
                log.info("Sent a message from the thread view")
                markReviewed(row.threadID)
                guard card.detail?.row.threadID == row.threadID else { return }
                card.isTyping = false
                detailLoader?.cancel()
                confirm(row.state.section == .working ? .messageQueued(for: agent) : .messageSent(to: agent))
            } catch {
                guard card.detail?.row.threadID == row.threadID else { return }
                log.error("Sending a message: \(String(describing: error), privacy: .public)")
                card.detail?.reply?.status = .notSent(reason: Self.replyFailure(error, machine: machine))
            }
        }
    }

    /// Stop asks once: the first click arms it, and a second click within a few seconds
    /// stops the run.
    func stopDetailRun() {
        guard card.phase == .detail, let detail = card.detail, detail.canStop else { return }
        switch detail.stop {
        case .idle, .notStopped:
            card.detail?.stop = .confirming
            stopReset?.cancel()
            stopReset = Task { [weak self] in
                try? await Task.sleep(for: Self.stopConfirmTime)
                guard !Task.isCancelled, let self, card.detail?.stop == .confirming else { return }
                card.detail?.stop = .idle
                pointerMoved()
            }
        case .confirming:
            stopReset?.cancel()
            card.detail?.stop = .stopping
            let row = detail.row
            let agent = AgentNames.agent(provider: row.providerInstanceID)
            let machine = source.machine?.machineName ?? "T3 Code"
            work = Task { [weak self] in
                guard let self else { return }
                do throws(MCPError) {
                    try await source.stopRun(threadID: row.threadID, runID: row.runID)
                    log.info("Stopped a run from the notch")
                    guard card.detail?.row.threadID == row.threadID else { return }
                    detailLoader?.cancel()
                    confirm(.stopped(agent))
                } catch {
                    guard card.detail?.row.threadID == row.threadID else { return }
                    log.error("Stopping a run: \(String(describing: error), privacy: .public)")
                    let failure = error.toolFailure
                    let reason =
                        if failure?.isAccessTooLow == true {
                            "T3 Code only lets apps signed in at the thread's access level or higher stop a run. Stop it in T3 Code."
                        } else if failure != nil {
                            "T3 Code didn't stop the run. Try again, or stop it in T3 Code."
                        } else {
                            "Couldn't reach \(machine), so the run wasn't stopped."
                        }
                    card.detail?.stop = .notStopped(reason: reason)
                }
            }
        case .stopping:
            break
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
            case .sent, .messageSent, .messageQueued: .done
            case .answeredElsewhere, .handledInT3Code, .stopped: nil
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
        detailLoader?.cancel()
        stopReset?.cancel()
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
            card.detail = nil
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
