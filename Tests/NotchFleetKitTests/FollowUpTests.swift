import Foundation
import Testing

@testable import NotchFleetKit

struct FollowUpTests {
    @Test func sendsTheMessageWithoutSpaceAroundIt() {
        let draft = FollowUpDraft(text: "\n  Now add tests for it.  \n", clientRequestID: "c-1")
        #expect(draft.message == "Now add tests for it.")
        #expect(
            draft.arguments(threadID: "t-1") == [
                "threadId": .string("t-1"), "message": .string("Now add tests for it."), "mode": .string("queue"),
                "clientRequestId": .string("c-1"),
            ])
    }

    @Test func keepsLinesInsideTheMessage() {
        let draft = FollowUpDraft(text: "Two things:\n- tests\n- docs")
        #expect(draft.message == "Two things:\n- tests\n- docs")
    }

    @Test func hasNothingToSendUntilSomethingIsTyped() {
        #expect(FollowUpDraft().message == nil)
        #expect(FollowUpDraft(text: " \n\t ").arguments(threadID: "t-1") == nil)
    }

    @Test func retriesWithTheSameRequestID() {
        var draft = FollowUpDraft(text: "Ship it")
        let first = draft.arguments(threadID: "t-1")?["clientRequestId"]
        draft.text += "."
        #expect(draft.arguments(threadID: "t-1")?["clientRequestId"] == first)
        #expect(FollowUpDraft().clientRequestID != FollowUpDraft().clientRequestID)
    }

    @Test func remembersTheThreadARunEndedIn() {
        let thread = ThreadSummary(threadID: "t-1", title: "Fix it", status: .running, runtimeMode: "full-access")
        let run = EndedRun(threadID: "t-1", runID: "r-1", result: .finished, endedAt: .now, thread: thread)
        #expect(run.thread?.runtimeMode == "full-access")
        #expect(EndedRun(threadID: "t-1", runID: nil, result: .failed, endedAt: .now).thread == nil)
    }
}
