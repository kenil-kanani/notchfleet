import Foundation
import Testing

@testable import NotchFleetKit

struct FleetOverviewTests {
    private let start = Date(timeIntervalSince1970: 1_797_148_800)

    private func thread(
        _ id: String, _ status: ThreadSummary.Status = .running, waiting: Bool = false, subagent: Bool = false,
        title: String? = nil, madeAfter seconds: TimeInterval = 0, run: String? = nil
    ) -> ThreadSummary {
        ThreadSummary(
            threadID: id, title: title ?? "Thread \(id)", status: status, waitingForInput: waiting,
            isSubagent: subagent, createdAt: start + seconds, latestRunID: run)
    }

    private func request(_ id: String, in thread: String, _ kind: AttentionItem.Kind, after seconds: TimeInterval = 0)
        -> AttentionItem
    {
        AttentionItem(id: id, threadID: thread, kind: kind, arrivedAt: start + seconds)
    }

    private func queue(_ items: AttentionItem...) -> AttentionQueue {
        var queue = AttentionQueue()
        for item in items { queue.insert(item) }
        return queue
    }

    // MARK: Rows

    @Test func leavesOutSubagents() {
        let overview = FleetOverview(
            threads: [thread("a"), thread("b", subagent: true)], attention: AttentionQueue())
        #expect(overview.rows.map(\.threadID) == ["a"])
    }

    @Test func saysWhatEachThreadIsDoing() {
        let overview = FleetOverview(
            threads: [
                thread("working"), thread("waiting", .waiting), thread("queued", .queued),
                thread("starting", .starting), thread("preparing", .preparing),
                thread("question", waiting: true), thread("approval", waiting: true),
                thread("secret", waiting: true), thread("unexplained", waiting: true),
            ],
            attention: queue(
                request("q", in: "question", .question), request("a", in: "approval", .approval, after: 1),
                request("w", in: "secret", .wait, after: 2))
        )
        let states = Dictionary(uniqueKeysWithValues: overview.rows.map { ($0.threadID, $0.state) })
        #expect(states["working"] == .working)
        // Waiting on background work it started is still working.
        #expect(states["waiting"] == .working)
        #expect(states["queued"] == .queued)
        #expect(states["starting"] == .starting)
        #expect(states["preparing"] == .starting)
        #expect(states["question"] == .question)
        #expect(states["approval"] == .approval)
        #expect(states["secret"] == .waiting)
        #expect(states["unexplained"] == .waiting)
    }

    @Test func showsAGuestMessageOnAThreadThatsStillWorking() {
        let overview = FleetOverview(
            threads: [thread("a")], attention: queue(request("guest:1", in: "a", .guestRequest)))
        #expect(overview.rows.first?.state == .guestRequest)
    }

    @Test func letsTheFirstRequestInTheQueueDecide() {
        let overview = FleetOverview(
            threads: [thread("a", waiting: true)],
            attention: queue(request("q", in: "a", .question), request("x", in: "a", .approval, after: 5)))
        #expect(overview.rows.first?.state == .question)
    }

    @Test func putsWhatNeedsYouFirstInTheOrderItAsked() {
        let overview = FleetOverview(
            threads: [
                thread("queued", .queued, madeAfter: 50), thread("working", madeAfter: 40),
                thread("later", waiting: true, madeAfter: 30), thread("first", waiting: true, madeAfter: 0),
                thread("starting", .starting, madeAfter: 60),
            ],
            attention: queue(
                request("2", in: "later", .approval, after: 10), request("1", in: "first", .question, after: 1))
        )
        #expect(overview.rows.map(\.threadID) == ["first", "later", "working", "starting", "queued"])
    }

    @Test func listsTheNewestThreadFirstSoRowsStayPut() {
        let threads = [thread("old", madeAfter: 0), thread("new", madeAfter: 100), thread("mid", madeAfter: 50)]
        let overview = FleetOverview(threads: threads, attention: AttentionQueue())
        #expect(overview.rows.map(\.threadID) == ["new", "mid", "old"])
        // The thread list comes newest-updated first, which changes all the time. The rows don't.
        #expect(FleetOverview(threads: threads.reversed(), attention: AttentionQueue()) == overview)
    }

    @Test func namesThreadsWithoutATitle() {
        let overview = FleetOverview(threads: [thread("a", title: "  ")], attention: AttentionQueue())
        #expect(overview.rows.first?.title == "A thread")
    }

    @Test func keepsTheRunOnlyWhileOneIsUnderWay() {
        let overview = FleetOverview(
            threads: [
                thread("working", run: "run-1"), thread("asking", waiting: true, run: "run-2"),
                thread("queued", .queued, run: "run-old"), thread("starting", .starting, run: "run-old"),
            ],
            attention: queue(request("q", in: "asking", .question))
        )
        let runs = Dictionary(uniqueKeysWithValues: overview.rows.map { ($0.threadID, $0.runID) })
        #expect(runs["working"] == "run-1")
        #expect(runs["asking"] == "run-2")
        #expect(runs["queued"] == .some(nil))
        #expect(runs["starting"] == .some(nil))
    }

    // MARK: Fitting and summing up

    @Test func countsTheRowsThatDontFit() {
        let threads = (0..<(FleetOverview.visibleLimit + 3)).map { thread("t\($0)", madeAfter: Double($0)) }
        let overview = FleetOverview(threads: threads, attention: AttentionQueue())
        #expect(overview.visibleRows.count == FleetOverview.visibleLimit)
        #expect(overview.hiddenCount == 3)
        #expect(FleetOverview(threads: Array(threads.prefix(2)), attention: AttentionQueue()).hiddenCount == 0)
    }

    @Test func putsTheMostImportantThingInTheHeadline() {
        #expect(FleetOverview().headline == "Nothing running")
        let overview = FleetOverview(
            threads: [
                thread("a"), thread("b"), thread("c", waiting: true), thread("d", .queued), thread("e", .starting),
            ],
            attention: queue(request("q", in: "c", .question))
        )
        #expect(overview.headline == "1 needs you")
        let two = FleetOverview(threads: [thread("a", waiting: true), thread("b", waiting: true)], attention: queue())
        #expect(two.headline == "2 need you")
        let working = FleetOverview(threads: [thread("a"), thread("b", .queued)], attention: queue())
        #expect(working.headline == "2 working")
        let ready = FleetOverview(threads: [], attention: queue(), review: [ended("a"), ended("b", .failed)])
        #expect(ready.headline == "2 to review")
    }

    // MARK: Ready for review

    private func ended(_ id: String, _ result: FleetState.RunResult = .finished, after seconds: TimeInterval = 0)
        -> EndedRun
    {
        EndedRun(
            threadID: id, runID: "\(id)-run", result: result, endedAt: start + seconds,
            thread: ThreadSummary(
                threadID: id, title: "Thread \(id)", status: .completed, projectID: "p", model: "gpt-5.5",
                runtimeMode: "full-access"))
    }

    @Test func listsEndedRunsLastNewestFirst() {
        let overview = FleetOverview(
            threads: [thread("working")], attention: queue(),
            review: [ended("old", after: 0), ended("new", .failed, after: 60)])
        #expect(overview.rows.map(\.threadID) == ["working", "new", "old"])
        #expect(overview.rows.map(\.state) == [.working, .failed, .finished])
        let new = overview.rows.first { $0.threadID == "new" }
        #expect(new?.endedAt == start + 60)
        #expect(new?.title == "Thread new")
        #expect(new?.model == "gpt-5.5")
        #expect(new?.runtimeMode == "full-access")
        #expect(new?.runID == nil)
    }

    @Test func showsAThreadThatsActiveAgainAsActive() {
        let overview = FleetOverview(threads: [thread("a")], attention: queue(), review: [ended("a")])
        #expect(overview.rows.map(\.state) == [.working])
    }

    @Test func groupsRowsIntoSections() {
        let overview = FleetOverview(
            threads: [thread("asking", waiting: true), thread("working"), thread("queued", .queued)],
            attention: queue(request("q", in: "asking", .question)),
            review: [ended("done")])
        #expect(overview.sections.map(\.section) == [.needsYou, .working, .review])
        #expect(overview.sections.map { $0.rows.map(\.threadID) } == [["asking"], ["working", "queued"], ["done"]])
        #expect(FleetOverview(threads: [thread("a")], attention: queue()).sections.map(\.section) == [.working])
    }

    @Test func leavesOutSectionsThatDontFit() {
        let threads = (0..<FleetOverview.visibleLimit).map { thread("t\($0)", madeAfter: Double($0)) }
        let overview = FleetOverview(threads: threads, attention: queue(), review: [ended("done")])
        #expect(overview.sections.map(\.section) == [.working])
        #expect(overview.hiddenCount == 1)
    }

    // MARK: Run starts

    @Test func readsWhenARunStarted() {
        let page = ThreadPage(
            items: [],
            recentRuns: [
                ThreadPage.Run(runID: "run-2", startedAt: start + 60, completedAt: nil),
                ThreadPage.Run(runID: "run-1", startedAt: start, completedAt: start + 30),
            ])
        #expect(page.startedAt(ofRun: "run-2") == start + 60)
        #expect(page.startedAt(ofRun: "run-3") == nil)
    }

    @Test func decodesTheFieldsTheFleetViewUses() throws {
        let json = """
            {"threadId":"t-1","title":"Fix it","status":"running","latestRunId":"run:t-1:ordinal:7",
             "createdAt":"2026-12-14T10:22:09.067Z","updatedAt":"2026-12-19T16:32:24.596Z"}
            """
        let thread = try JSONDecoder().decode(ThreadSummary.self, from: Data(json.utf8))
        #expect(thread.latestRunID == "run:t-1:ordinal:7")
        #expect(thread.createdAt == ISODate.parse("2026-12-14T10:22:09.067Z"))
    }
}
