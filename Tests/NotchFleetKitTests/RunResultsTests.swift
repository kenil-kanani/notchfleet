import Foundation
import Testing

@testable import NotchFleetKit

struct RunResultsTests {
    private let start = Date(timeIntervalSince1970: 1_797_148_800)

    private func run(_ thread: String, _ result: FleetState.RunResult = .finished, after seconds: TimeInterval = 0)
        -> EndedRun
    {
        EndedRun(threadID: thread, runID: "\(thread)-run", result: result, endedAt: start + seconds)
    }

    // MARK: Waiting for a card

    @Test func showsResultsOldestFirst() {
        var runs = EndedRuns()
        runs.add(run("a"))
        runs.add(run("b", .failed, after: 10))
        #expect(runs.next(at: start + 20) == run("a"))
        #expect(runs.next(at: start + 20) == run("b", .failed, after: 10))
        #expect(runs.next(at: start + 20) == nil)
    }

    @Test func dropsARunYouAlreadyLookedAt() {
        var runs = EndedRuns()
        runs.add(run("a"))
        runs.add(run("b"))
        #expect(runs.contains(threadID: "a"))
        runs.remove(threadID: "a")
        #expect(!runs.contains(threadID: "a"))
        #expect(runs.next(at: start) == run("b"))
    }

    @Test func keepsOnlyEachThreadsLatestRun() {
        var runs = EndedRuns()
        runs.add(run("a"))
        runs.add(run("b", after: 5))
        runs.add(run("a", .failed, after: 10))
        #expect(runs.runs == [run("b", after: 5), run("a", .failed, after: 10)])
    }

    @Test func keepsAFewAtMost() {
        var runs = EndedRuns()
        for (index, thread) in ["a", "b", "c", "d"].enumerated() { runs.add(run(thread, after: Double(index))) }
        #expect(runs.runs.map(\.threadID) == ["b", "c", "d"])
    }

    @Test func dropsResultsThatAreNoLongerNews() {
        var runs = EndedRuns()
        runs.add(run("a"))
        runs.add(run("b", after: 200))
        #expect(runs.next(at: start + EndedRuns.freshFor + 1) == run("b", after: 200))
        #expect(runs.isEmpty)
    }

    // MARK: What a run ended with

    @Test func readsTheRunsLastMessageAndTime() {
        let page = ThreadPage(
            items: [
                .init(
                    position: 3, type: "assistant_message", status: "completed", text: "Looking into it.", runID: "r-2"),
                .init(
                    position: 9, type: "assistant_message", status: "completed", text: "**Done.** All tests pass.",
                    runID: "r-2"),
                .init(position: 12, type: "user_message", status: "completed", text: "Thanks!", runID: "r-3"),
                .init(position: 13, type: "assistant_message", status: "completed", text: "Next run", runID: "r-3"),
            ],
            recentRuns: [
                .init(runID: "r-3", startedAt: start + 500, completedAt: nil),
                .init(runID: "r-2", startedAt: start, completedAt: start + 400),
            ]
        )
        #expect(page.detail(ofRun: "r-2") == RunDetail(message: "Done. All tests pass.", duration: 400))
    }

    @Test func readsWhyARunFailed() {
        let page = ThreadPage(items: [
            .init(position: 4, type: "assistant_message", status: "completed", text: "Upgrading.", runID: "r-1"),
            .init(
                position: 7, type: "error", status: "failed", title: "Usage limit",
                text: "Claude usage limit reached. Send the message again once the limit resets.", runID: "r-1"),
        ])
        #expect(
            page.detail(ofRun: "r-1").failure
                == .init(
                    title: "Usage limit",
                    message: "Claude usage limit reached. Send the message again once the limit resets."))
    }

    @Test func withoutARunTheNewestItemsCount() {
        let page = ThreadPage(items: [
            .init(position: 1, type: "assistant_message", status: "completed", text: "First", runID: "r-1"),
            .init(position: 2, type: "assistant_message", status: "completed", text: "Second", runID: "r-2"),
        ])
        #expect(page.detail(ofRun: nil).message == "Second")
        #expect(page.detail(ofRun: "r-9") == RunDetail())
    }

    @Test func decodesRunsFromAThreadRead() throws {
        let json = #"""
            {"thread":{"threadId":"t-1"},"recentRuns":[{"runId":"r-1","ordinal":1,"status":"completed",
            "providerInstanceId":"claudeAgent","model":"claude-opus-5-5","requestedAt":"2026-12-13T20:40:17.218Z",
            "startedAt":"2026-12-13T20:40:17.243Z","completedAt":"2026-12-13T20:46:57.243Z"}],
            "items":[{"position":5,"visibility":"local","sourceThreadId":"t-1","itemId":"i-5","runId":"r-1",
            "messageId":"m-5","createdBy":"agent","creationSource":"provider","type":"assistant_message",
            "status":"completed","title":null,"text":"Added the toggle.","textTruncated":false,
            "updatedAt":"2026-12-13T20:46:57.000Z"}],"nextPosition":5,"hasMore":false}
            """#
        let page = try JSONDecoder().decode(ThreadPage.self, from: Data(json.utf8))
        #expect(page.detail(ofRun: "r-1") == RunDetail(message: "Added the toggle.", duration: 400))
    }

    @Test func writesHowLongARunTook() {
        #expect(RunTime.text(for: 40) == "40s")
        #expect(RunTime.text(for: 400) == "6m 40s")
        #expect(RunTime.text(for: 540) == "9m")
        #expect(RunTime.text(for: 3_900) == "1h 5m")
        #expect(RunTime.text(for: 7_200) == "2h")
    }

    // MARK: Plain text

    @Test func turnsMarkdownIntoPlainLines() {
        let markdown = """
            ## Summary

            Added a **theme toggle** under `Settings → Appearance`, see [the docs](https://example.com).

            - Updated 12 snapshots
            * [x] All 214 tests pass
            > Quoted note

            ```swift
            let hidden = true
            ```

            | File | Change |
            | --- | --- |
            ---
            1. Last step
            """
        #expect(
            MessagePreview.plainText(markdown) == """
                Summary
                Added a theme toggle under Settings → Appearance, see the docs.
                • Updated 12 snapshots
                • All 214 tests pass
                Quoted note
                1. Last step
                """)
    }

    @Test func emptyMarkdownHasNoText() {
        #expect(MessagePreview.plainText("") == nil)
        #expect(MessagePreview.plainText("```\ncode only\n```") == nil)
    }

    @Test func keepsTheStartOfLongMessages() {
        let long = String(repeating: "word ", count: 400)
        #expect(MessagePreview.plainText(long)?.count == MessagePreview.maxLength)
    }

    // MARK: Countdown

    @Test func aCountdownStopsWhileHeld() {
        var countdown = Countdown(total: 4, startingAt: start)
        #expect(countdown.remaining(at: start + 1) == 3)
        countdown.pause(at: start + 1)
        #expect(countdown.remaining(at: start + 10) == 3)
        #expect(!countdown.isRunning)
        countdown.resume(at: start + 10)
        #expect(countdown.remaining(at: start + 12) == 1)
        #expect(countdown.fraction(at: start + 12) == 0.25)
        #expect(countdown.remaining(at: start + 20) == 0)
    }
}
