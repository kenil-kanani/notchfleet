import AppKit
import NotchFleetKit
import OSLog

/// Follows one machine's agents live: a push stream for each kind of thread event, plus the
/// thread list every few seconds, which also catches waits that send no events.
@MainActor
final class FleetMonitor {
    /// How often the thread list is read while agents work or wait, and while all is quiet.
    private static let busyRefresh: Duration = .seconds(5)
    private static let quietRefresh: Duration = .seconds(15)
    /// How long Peek looks happy after a run finishes.
    private static let finishedLook: Duration = .seconds(4)

    private let model: AppModel
    private let log = Logger(subsystem: "app.notchfleet.NotchFleet", category: "fleet")
    private var tracker = FleetTracker()
    private var credential: T3Credential?
    private var client: MCPClient?
    private var streams: [Task<Void, Never>] = []
    private var refresher: Task<Void, Never>?
    private var finishedTimer: Task<Void, Never>?
    /// Waiting threads already asked about pending questions, so they aren't asked every time.
    private var askedAboutQuestions: Set<String> = []
    /// Active threads from the latest list, by ID.
    private(set) var threads: [String: ThreadSummary] = [:]
    /// Project names by ID, read once and again when a new project shows up.
    private var projectTitles: [String: String] = [:]
    /// Each thread's project, kept after the thread leaves the active list, so runs ready for
    /// review can still be named.
    private var projectIDs: [String: String] = [:]
    private var projectsReadAt: Date?
    /// When each run under way started, by run ID, read once each for the fleet view.
    private var runStarts: [String: Date] = [:]
    /// Runs already asked about, so one whose start can't be read isn't asked about again.
    private var askedAboutRuns: Set<String> = []
    private var wakeObserver: (any NSObjectProtocol)?

    /// Called when T3 Code stops answering or refuses the sign-in, so the connection is checked.
    var onTrouble: () -> Void = {}

    init(model: AppModel) {
        self.model = model
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
    }

    /// Starts following a machine. Does nothing if it's already following this sign-in.
    func start(_ credential: T3Credential) {
        if let current = self.credential, current.address == credential.address,
            current.accessToken == credential.accessToken
        {
            return
        }
        stop()
        self.credential = credential
        client = MCPClient(endpoint: credential.address.mcpURL, token: credential.accessToken)
        let events = MCPEventStream(endpoint: credential.address.mcpURL, token: credential.accessToken)
        streams = ThreadEventType.allCases.map { type in
            Task { [weak self] in await self?.follow(type, with: events) }
        }
        refreshSoon()
        log.info("Following \(credential.address.displayName, privacy: .public)")
    }

    /// Stops following and forgets what it knew.
    func stop() {
        guard credential != nil else { return }
        streams.forEach { $0.cancel() }
        streams = []
        refresher?.cancel()
        refresher = nil
        finishedTimer?.cancel()
        credential = nil
        client = nil
        askedAboutQuestions = []
        threads = [:]
        projectTitles = [:]
        projectIDs = [:]
        projectsReadAt = nil
        runStarts = [:]
        askedAboutRuns = []
        model.activeThreads = []
        tracker.reset()
        model.fleet.unseenResult = nil
        model.endedRuns = EndedRuns()
        if !model.reviewList.isEmpty { model.reviewList = ReviewList() }
        publish()
    }

    /// Reconnects everything, for after the Mac wakes.
    func restart() {
        guard let credential else { return }
        stop()
        start(credential)
    }

    // MARK: Events

    private func follow(_ type: ThreadEventType, with events: MCPEventStream) async {
        var cursor: String?
        var retryDelay: Duration = .seconds(1)
        while !Task.isCancelled {
            do {
                let items = try await events.open(type.rawValue, cursor: cursor)
                retryDelay = .seconds(1)
                for try await item in items {
                    switch item {
                    case .active(let position, let truncated):
                        cursor = position
                        // Events were missed, so rebuild from the thread list.
                        if truncated { missedEvents(of: type) }
                    case .event(let occurrence):
                        cursor = occurrence.cursor ?? cursor
                        receive(occurrence)
                    case .heartbeat(let position):
                        cursor = position ?? cursor
                    case .error(let message):
                        log.error("\(type.rawValue, privacy: .public) stream: \(message, privacy: .public)")
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                log.error(
                    "\(type.rawValue, privacy: .public) stream ended: \(String(describing: error), privacy: .public)")
                onTrouble()
            }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: retryDelay)
            retryDelay = min(retryDelay * 2, .seconds(30))
        }
    }

    private func receive(_ occurrence: EventOccurrence) {
        guard let event = try? occurrence.decode(ThreadEvent.self) else { return }
        log.debug("\(occurrence.name, privacy: .public) event")
        let now = Date.now
        if let result = tracker.apply(event, at: now), let threadID = event.threadID {
            show(result)
            // T3 Code's clock can run ahead of this Mac's, so a run never ends in the future.
            let endedAt = min(event.occurredAt ?? now, now)
            let ended = EndedRun(
                threadID: threadID, runID: event.runID, result: result, endedAt: endedAt, thread: threads[threadID])
            model.endedRuns.add(ended)
            model.reviewList.add(ended)
        }
        if let threadID = event.threadID { askedAboutQuestions.remove(threadID) }
        publish()
        // An event usually means a thread started or stopped working too.
        refreshSoon()
    }

    private func missedEvents(of type: ThreadEventType) {
        if type == .guestRequest || type == .guestRequestResolved { tracker.forgetGuestRequests() }
        askedAboutQuestions = []
        refreshSoon()
    }

    // MARK: Thread list

    /// Reads the thread list now, then keeps reading it on a timer.
    private func refreshSoon() {
        refresher?.cancel()
        refresher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = await refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Reads the thread list. Returns how long to wait before the next read.
    private func refresh() async -> Duration {
        guard let client else { return Self.quietRefresh }
        let takenAt = Date.now
        let list: ThreadList
        do {
            list = try await client.callTool(
                "t3_thread_list",
                arguments: [
                    "allProjects": .bool(true),
                    "statuses": .array(ThreadSummary.activeStatuses.map { .string($0.rawValue) }),
                    "limit": .number(100),
                ]
            )
        } catch {
            guard !Task.isCancelled else { return Self.quietRefresh }
            log.error("Thread list: \(String(describing: error), privacy: .public)")
            onTrouble()
            return Self.quietRefresh
        }

        // Waits that no event explained yet: ask once whether they're questions.
        var pendingQuestions: [String: [String]] = [:]
        let waiting = list.threads.filter { $0.isWaiting && !$0.isSubagent }
        askedAboutQuestions.formIntersection(waiting.map(\.threadID))
        for thread in waiting
        where !tracker.hasRequests(inThread: thread.threadID) && !askedAboutQuestions.contains(thread.threadID) {
            askedAboutQuestions.insert(thread.threadID)
            let pending: PendingQuestions? = try? await client.callTool(
                "t3_pending_request",
                arguments: ["action": .string("list"), "threadId": .string(thread.threadID)]
            )
            if let pending { pendingQuestions[thread.threadID] = pending.requestIds }
        }
        guard !Task.isCancelled else { return Self.quietRefresh }

        threads = Dictionary(list.threads.map { ($0.threadID, $0) }, uniquingKeysWith: { _, last in last })
        for thread in list.threads { projectIDs[thread.threadID] = thread.projectID ?? projectIDs[thread.threadID] }
        if model.activeThreads != list.threads { model.activeThreads = list.threads }
        // Saved only when it changed: every write updates the fleet view.
        var review = model.reviewList
        review.prune(activeThreads: list.threads, at: takenAt)
        if review != model.reviewList { model.reviewList = review }
        let liveRuns = Set(list.threads.compactMap(\.latestRunID))
        runStarts = runStarts.filter { liveRuns.contains($0.key) }
        askedAboutRuns.formIntersection(liveRuns)
        tracker.apply(list.threads, pendingQuestions: pendingQuestions, takenAt: takenAt)
        publish()
        return tracker.runningThreads > 0 || !tracker.attention.isEmpty ? Self.busyRefresh : Self.quietRefresh
    }

    // MARK: Cards

    /// The machine this monitor follows.
    var machine: T3Credential? { credential }

    /// Reads a waiting question's text and options.
    func readQuestion(_ requestID: String, inThread threadID: String) async throws(MCPError) -> QuestionRequest {
        guard let client else { throw .unreachable }
        return try await client.callTool(
            "t3_pending_request",
            arguments: ["action": .string("read"), "threadId": .string(threadID), "requestId": .string(requestID)]
        )
    }

    /// Sends answers. Returns once T3 Code has taken them.
    func answer(_ requestID: String, inThread threadID: String, with answers: JSONValue) async throws(MCPError) {
        guard let client else { throw .unreachable }
        let _: JSONValue = try await client.callTool(
            "t3_pending_request",
            arguments: [
                "action": .string("respond"), "threadId": .string(threadID), "requestId": .string(requestID),
                "answers": answers,
            ]
        )
        // T3 Code took it, so the question is over even before its event arrives.
        tracker.resolve(requestID)
        publish()
        refreshSoon()
    }

    /// Sends a message to a thread whose run finished, as its next turn. Returns once T3
    /// Code has taken it.
    func sendFollowUp(_ draft: FollowUpDraft, toThread threadID: String) async throws(MCPError) {
        guard let client else { throw .unreachable }
        guard let arguments = draft.arguments(threadID: threadID) else { return }
        let _: JSONValue = try await client.callTool("t3_thread_send", arguments: arguments)
        // The thread is working again, so Peek should know soon.
        refreshSoon()
    }

    /// Stops a thread's run. Returns once T3 Code has taken it. With `runID`, a run that
    /// started since can't be stopped by surprise.
    func stopRun(threadID: String, runID: String?) async throws(MCPError) {
        guard let client else { throw .unreachable }
        var arguments: [String: JSONValue] = [
            "threadId": .string(threadID), "clientRequestId": .string(UUID().uuidString),
        ]
        if let runID { arguments["runId"] = .string(runID) }
        let _: JSONValue = try await client.callTool("t3_thread_interrupt", arguments: arguments)
        refreshSoon()
    }

    /// What a thread's newest run is doing or did, for the thread view.
    func threadActivity(threadID: String) async throws(MCPError) -> ThreadActivity {
        guard let client else { throw .unreachable }
        let page: ThreadPage = try await client.callTool(
            "t3_thread_read",
            arguments: [
                "threadId": .string(threadID), "view": .string("activity"), "limit": .number(30),
                "runLimit": .number(1), "maxCharsPerItem": .number(3000),
            ]
        )
        return ThreadActivity(page: page)
    }

    /// What an approval or a wait asks for, from the thread's newest activity. Nil when it
    /// can't be read, and the card then says less.
    func requestDetail(for item: AttentionItem) async -> RequestDetail? {
        guard let client, item.kind == .approval || item.kind == .wait else { return nil }
        let page: ThreadPage
        do {
            page = try await client.callTool(
                "t3_thread_read",
                arguments: [
                    "threadId": .string(item.threadID), "view": .string("activity"), "limit": .number(20),
                    "runLimit": .number(1), "maxCharsPerItem": .number(2000),
                ]
            )
        } catch {
            log.error("Reading a request: \(String(describing: error), privacy: .public)")
            return nil
        }
        return item.kind == .approval ? page.waitingApproval : page.waitingRequest
    }

    /// What a run ended with: the agent's last message, or the error it stopped on. Nil when
    /// it can't be read, and the card then says less.
    func runDetail(for run: EndedRun) async -> RunDetail? {
        guard let client else { return nil }
        let failed = run.result == .failed
        let page: ThreadPage
        do {
            // Messages are enough for a finished run. A failure's error is an activity item.
            page = try await client.callTool(
                "t3_thread_read",
                arguments: [
                    "threadId": .string(run.threadID), "view": .string(failed ? "activity" : "messages"),
                    "limit": .number(failed ? 20 : 6), "runLimit": .number(3),
                    "maxCharsPerItem": .number(failed ? 1000 : 2000),
                ]
            )
        } catch {
            log.error("Reading a run: \(String(describing: error), privacy: .public)")
            return nil
        }
        return page.detail(ofRun: run.runID)
    }

    /// When a thread's run started, reading the thread once if the run is new. Nil when T3
    /// Code doesn't say.
    func runStart(threadID: String, runID: String) async -> Date? {
        if let start = runStarts[runID] { return start }
        guard let client, askedAboutRuns.insert(runID).inserted else { return nil }
        let page: ThreadPage
        do {
            // Only the newest run matters, and none of the items.
            page = try await client.callTool(
                "t3_thread_read",
                arguments: [
                    "threadId": .string(threadID), "view": .string("messages"), "limit": .number(1),
                    "runLimit": .number(1), "maxCharsPerItem": .number(200),
                ]
            )
        } catch {
            log.error("Reading when a run started: \(String(describing: error), privacy: .public)")
            return nil
        }
        let start = page.startedAt(ofRun: runID)
        if let start { runStarts[runID] = start }
        return start
    }

    /// The thread's project name, reading the project list if this project is new.
    func projectTitle(for threadID: String) async -> String? {
        guard let projectID = threads[threadID]?.projectID ?? projectIDs[threadID] else { return nil }
        if let title = projectTitles[projectID] { return title }
        // Read at most once a minute, so a project that's gone isn't asked about forever.
        if let projectsReadAt, Date.now.timeIntervalSince(projectsReadAt) < 60 { return nil }
        guard let client else { return nil }
        projectsReadAt = .now
        var cursor: Int? = 0
        while let current = cursor {
            guard
                let page: ProjectList = try? await client.callTool(
                    "t3_project_list", arguments: ["cursor": .number(Double(current)), "limit": .number(100)])
            else { break }
            for project in page.projects { projectTitles[project.id] = project.title }
            cursor = page.nextCursor.flatMap { $0 > current ? $0 : nil }
        }
        return projectTitles[projectID]
    }

    // MARK: Output

    private func publish() {
        if model.fleet.runningThreads != tracker.runningThreads {
            model.fleet.runningThreads = tracker.runningThreads
        }
        if model.fleet.attention != tracker.attention {
            model.fleet.attention = tracker.attention
        }
    }

    private func show(_ result: FleetState.RunResult) {
        switch result {
        case .failed:
            // Stays until the person looks.
            finishedTimer?.cancel()
            model.fleet.unseenResult = .failed
        case .finished:
            // A failure that hasn't been seen matters more.
            guard model.fleet.unseenResult != .failed else { return }
            model.fleet.unseenResult = .finished
            finishedTimer?.cancel()
            finishedTimer = Task { [weak self] in
                try? await Task.sleep(for: Self.finishedLook)
                guard !Task.isCancelled, let self, model.fleet.unseenResult == .finished else { return }
                model.fleet.unseenResult = nil
            }
        }
    }
}
