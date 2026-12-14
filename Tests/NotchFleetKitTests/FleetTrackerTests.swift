import Foundation
import Testing

@testable import NotchFleetKit

struct FleetTrackerTests {
    private let start = Date(timeIntervalSince1970: 2_000_000_000)

    private func event(_ kind: ThreadEvent.Kind, thread: String = "t-1", subagent: Bool = false) -> ThreadEvent {
        ThreadEvent(id: UUID().uuidString, threadID: thread, occurredAt: start, isSubagentChild: subagent, kind: kind)
    }

    @Test func countsWorkingMainThreads() {
        var tracker = FleetTracker()
        tracker.apply(
            [
                ThreadSummary(threadID: "a", status: .running),
                ThreadSummary(threadID: "b", status: .starting),
                ThreadSummary(threadID: "c", status: .running, isSubagent: true),
                ThreadSummary(threadID: "d", status: .running, waitingForInput: true),
                ThreadSummary(threadID: "e", status: .waiting),
            ],
            takenAt: start
        )
        #expect(tracker.runningThreadIDs == ["a", "b", "e"])
        #expect(tracker.runningThreads == 3)
        #expect(tracker.attention.items.map(\.threadID) == ["d"])
    }

    @Test func aQuestionEventNeedsYouUntilItsAnswered() {
        var tracker = FleetTracker()
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start)
        #expect(tracker.attention.current?.kind == .question)
        #expect(tracker.attention.current?.id == "r-1")

        tracker.apply(event(.inputResolved(requestID: "r-1")), at: start)
        #expect(tracker.attention.isEmpty)
    }

    @Test func anAnswerSentFromHereClearsTheQuestionRightAway() {
        var tracker = FleetTracker()
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start)
        tracker.apply(event(.needsInput(requestID: "r-2", input: .userInput), thread: "t-2"), at: start)
        tracker.resolve("r-1")
        #expect(tracker.attention.items.map(\.id) == ["r-2"])
        // Its event arriving later changes nothing.
        tracker.apply(event(.inputResolved(requestID: "r-1")), at: start)
        #expect(tracker.attention.items.map(\.id) == ["r-2"])
    }

    @Test func approvalsAndGuestsHaveTheirOwnKinds() {
        var tracker = FleetTracker()
        tracker.apply(event(.needsInput(requestID: "r-1", input: .approval)), at: start)
        tracker.apply(event(.guestRequest(messageID: "g-1"), thread: "t-2"), at: start)
        #expect(tracker.attention.items.map(\.kind) == [.approval, .guestRequest])

        tracker.apply(event(.guestRequestResolved(messageID: "g-1"), thread: "t-2"), at: start)
        #expect(tracker.attention.items.map(\.kind) == [.approval])
    }

    @Test func subagentsAreLeftOut() {
        var tracker = FleetTracker()
        let result = tracker.apply(event(.runSettled(.failed), subagent: true), at: start)
        tracker.apply(event(.needsInput(requestID: "r", input: .userInput), subagent: true), at: start)
        #expect(result == nil)
        #expect(tracker.attention.isEmpty)
    }

    @Test func settledRunsReportFinishedAndFailedOnly() {
        var tracker = FleetTracker()
        #expect(tracker.apply(event(.runSettled(.completed)), at: start) == .finished)
        #expect(tracker.apply(event(.runSettled(.failed)), at: start) == .failed)
        #expect(tracker.apply(event(.runSettled(.interrupted)), at: start) == nil)
        #expect(tracker.apply(event(.runSettled(.cancelled)), at: start) == nil)
    }

    @Test func aSettledRunStopsWorkingAndClearsItsRequests() {
        var tracker = FleetTracker()
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running)], takenAt: start)
        tracker.apply(event(.needsInput(requestID: "r-1", input: .approval)), at: start)
        tracker.apply(event(.guestRequest(messageID: "g-1")), at: start)

        tracker.apply(event(.runSettled(.completed)), at: start)
        #expect(tracker.runningThreads == 0)
        #expect(tracker.attention.items.map(\.kind) == [.guestRequest])
    }

    @Test func aWaitWithNoEventStillNeedsYou() {
        var tracker = FleetTracker()
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running, waitingForInput: true)], takenAt: start)
        #expect(tracker.attention.current?.kind == .wait)
        #expect(tracker.attention.current?.kind.peekStatus == .approval)
        #expect(!tracker.hasRequests(inThread: "t-1"))

        // The question event explains it, so the wait gives way.
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start)
        #expect(tracker.attention.items.map(\.id) == ["r-1"])
        #expect(tracker.hasRequests(inThread: "t-1"))
    }

    @Test func aGuestRequestKeepsTheGuestsName() {
        var tracker = FleetTracker()
        let guest = ThreadEvent(
            id: "m-1", threadID: "t-1", occurredAt: start, actorName: "Maya", kind: .guestRequest(messageID: "g-1"))
        tracker.apply(guest, at: start)
        #expect(tracker.attention.current?.askedBy == "Maya")
        #expect(tracker.attention.current?.kind == .guestRequest)
    }

    @Test func pendingQuestionsFromTheListAreQuestions() {
        var tracker = FleetTracker()
        tracker.apply(
            [ThreadSummary(threadID: "t-1", status: .running, waitingForInput: true)],
            pendingQuestions: ["t-1": ["r-1", "r-2"]],
            takenAt: start
        )
        #expect(tracker.attention.items.map(\.id) == ["r-1", "r-2"])
        #expect(tracker.attention.items.allSatisfy { $0.kind == .question })
    }

    @Test func theListDropsRequestsThatAreNoLongerWaiting() {
        var tracker = FleetTracker()
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start)
        // The answer's event was missed. The next list shows the thread working again.
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running)], takenAt: start.addingTimeInterval(5))
        #expect(tracker.attention.isEmpty)
        #expect(tracker.runningThreads == 1)
    }

    @Test func theListKeepsRequestsNoticedAfterItWasAskedFor() {
        var tracker = FleetTracker()
        // The list was asked for, then a question arrived before the list came back.
        let takenAt = start
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start.addingTimeInterval(1))
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running)], takenAt: takenAt)
        #expect(tracker.attention.items.map(\.id) == ["r-1"])
    }

    @Test func theListLeavesGuestRequestsAlone() {
        var tracker = FleetTracker()
        tracker.apply(event(.guestRequest(messageID: "g-1")), at: start)
        tracker.apply([], takenAt: start.addingTimeInterval(5))
        #expect(tracker.attention.items.map(\.kind) == [.guestRequest])

        tracker.forgetGuestRequests()
        #expect(tracker.attention.isEmpty)
    }

    @Test func aQuestionStopsTheThreadCountingAsWorking() {
        var tracker = FleetTracker()
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running)], takenAt: start)
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput)), at: start)
        #expect(tracker.runningThreads == 0)
    }

    @Test func resetForgetsEverything() {
        var tracker = FleetTracker()
        tracker.apply([ThreadSummary(threadID: "t-1", status: .running)], takenAt: start)
        tracker.apply(event(.needsInput(requestID: "r-1", input: .userInput), thread: "t-2"), at: start)
        tracker.reset()
        #expect(tracker.runningThreads == 0)
        #expect(tracker.attention.isEmpty)
    }
}
