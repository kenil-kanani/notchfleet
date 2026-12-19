import Foundation
import Testing

@testable import NotchFleetKit

struct ThreadActivityTests {
    private func item(
        _ position: Int, _ type: String, _ text: String?, status: String = "completed", title: String? = nil,
        run: String = "run-2", isCut: Bool = false
    ) -> ThreadPage.Item {
        ThreadPage.Item(
            position: position, type: type, status: status, title: title, text: text, runID: run,
            itemID: "item-\(position)", isCut: isCut)
    }

    private func page(_ items: ThreadPage.Item...) -> ThreadPage {
        ThreadPage(items: items, recentRuns: [ThreadPage.Run(runID: "run-2", startedAt: nil, completedAt: nil)])
    }

    // MARK: Steps

    @Test func readsACommandAndWhatItPrinted() throws {
        let step = try #require(
            ActivityStep(item: item(1, "command_execution", "$ npm test\n\n# tests 51\n# pass 51\n")))
        #expect(step.kind == .command)
        #expect(step.title == "npm test")
        #expect(step.output == "# tests 51\n# pass 51")
        #expect(step.status == .done)
        #expect(step.id == "item-1")
    }

    @Test func readsACommandStillRunningOrFailed() throws {
        let running = try #require(ActivityStep(item: item(1, "command_execution", "$ make", status: "in_progress")))
        #expect(running.status == .running)
        #expect(running.output == nil)
        let failed = try #require(ActivityStep(item: item(2, "command_execution", "$ make", status: "failed")))
        #expect(failed.status == .failed)
    }

    @Test func readsAFileChangeAndCountsItsLines() throws {
        let diff = """
            /Users/me/app/src/config/pricing.ts
            --- /Users/me/app/src/config/pricing.ts
            +++ /Users/me/app/src/config/pricing.ts
            @@ -1,3 +1,4 @@
             export const plans = {
            -  pro: 9,
            +  pro: 12,
            +  team: 30,
             }
            """
        let step = try #require(ActivityStep(item: item(1, "file_change", diff)))
        #expect(step.kind == .fileChange)
        #expect(step.title == "pricing.ts")
        #expect(step.place == "src/config")
        #expect(step.output?.hasPrefix("@@ -1,3 +1,4 @@") == true)
        #expect(step.additions == 2)
        #expect(step.deletions == 1)
    }

    @Test func leavesOutCountsForACutOrFailedChange() throws {
        let cut = try #require(
            ActivityStep(item: item(1, "file_change", "/app/a.ts\n--- /app/a.ts\n+++ /app/a.ts\n+x", isCut: true)))
        #expect(cut.additions == nil)
        #expect(cut.isCut)
        let failed = try #require(
            ActivityStep(
                item: item(2, "file_change", "/app/a.ts\nError: Found 2 matches of the string", status: "failed")))
        #expect(failed.status == .failed)
        #expect(failed.output == "Error: Found 2 matches of the string")
        #expect(failed.additions == nil)
    }

    @Test func namesATool() throws {
        let titled = try #require(
            ActivityStep(
                item: item(
                    1, "dynamic_tool", #"{"toolName":"mcp__vercel__list_deployments""#, title: "List Deployments")))
        #expect(titled.kind == .tool)
        #expect(titled.title == "List Deployments")
        let cut = try #require(
            ActivityStep(item: item(2, "dynamic_tool", #"{"toolName":"mcp__t3-code__t3_background_wait","input":{"#)))
        #expect(cut.title == "t3 background wait")
        let plain = try #require(ActivityStep(item: item(3, "dynamic_tool", #"{"toolName":"ToolSearch","input""#)))
        #expect(plain.title == "ToolSearch")
    }

    @Test func readsAnError() throws {
        let step = try #require(
            ActivityStep(item: item(1, "error", "Claude usage limit reached.", title: "Usage limit")))
        #expect(step.kind == .error)
        #expect(step.status == .failed)
        #expect(step.title == "Usage limit")
        #expect(step.output == "Claude usage limit reached.")
    }

    @Test func skipsWhatIsntAStep() {
        #expect(ActivityStep(item: item(1, "assistant_message", "Done.")) == nil)
        #expect(ActivityStep(item: item(2, "reasoning", "Thinking", title: "Thinking")) == nil)
        #expect(ActivityStep(item: item(3, "checkpoint", "[]")) == nil)
        #expect(ActivityStep(item: item(4, "command_execution", "$ ")) == nil)
    }

    @Test func keepsTheEndOfALongCommandsOutput() {
        let output = (1...30).map { "line \($0)" }.joined(separator: "\n")
        let step = ActivityStep(id: "a", kind: .command, status: .done, title: "make", output: output)
        #expect(
            step.outputLines
                == [.text("line 1"), .text("line 2"), .text("line 3"), .skipped(19)]
                + (23...30).map { .text("line \($0)") })
        let short = ActivityStep(id: "b", kind: .command, status: .done, title: "ls", output: "a\nb")
        #expect(short.outputLines == [.text("a"), .text("b")])
        #expect(ActivityStep(id: "c", kind: .command, status: .done, title: "true").outputLines.isEmpty)
    }

    @Test func keepsTheStartOfALongDiff() {
        let diff = (1...20).map { "+line \($0)" }.joined(separator: "\n")
        let step = ActivityStep(id: "a", kind: .fileChange, status: .done, title: "a.ts", output: diff)
        #expect(step.outputLines == (1...12).map { .text("+line \($0)") } + [.skipped(8)])
    }

    // MARK: A run's activity

    @Test func keepsTheNewestStepsOfTheNewestRun() {
        var items = [item(0, "command_execution", "$ old", run: "run-1")]
        items += (1...8).map { item($0, "command_execution", "$ step \($0)") }
        let activity = ThreadActivity(
            page: ThreadPage(
                items: items.reversed(), recentRuns: [ThreadPage.Run(runID: "run-2", startedAt: nil, completedAt: nil)])
        )
        #expect(activity.steps.map(\.title) == (3...8).map { "step \($0)" })
    }

    @Test func readsTheLatestMessage() {
        let activity = ThreadActivity(
            page: page(
                item(1, "assistant_message", "Making the change."),
                item(2, "command_execution", "$ npm test"),
                item(3, "assistant_message", "All **51 tests** pass.")))
        #expect(activity.message == "All 51 tests pass.")
    }

    @Test func readsTheFilesTheRunChanged() {
        let json =
            #"[{"path":"src/a.ts","kind":"modified","additions":8,"deletions":0},{"path":"b.ts","kind":"added","additions":3,"deletions":2}]"#
        let activity = ThreadActivity(page: page(item(1, "checkpoint", json)))
        #expect(
            activity.changedFiles == [
                ChangedFile(path: "src/a.ts", additions: 8, deletions: 0),
                ChangedFile(path: "b.ts", additions: 3, deletions: 2),
            ])
        #expect(activity.changedFiles.first?.name == "a.ts")
        #expect(activity.additions == 11)
        #expect(activity.deletions == 2)
    }

    @Test func ignoresACheckpointCutShortOrFromAnEarlierRun() {
        let earlier = ThreadActivity(
            page: page(item(1, "checkpoint", #"[{"path":"a.ts","additions":1,"deletions":0}]"#, run: "run-1")))
        #expect(earlier.changedFiles.isEmpty)
        let cut = ThreadActivity(page: page(item(1, "checkpoint", #"[{"path":"a.ts","addi"#, isCut: true)))
        #expect(cut.changedFiles.isEmpty)
        #expect(cut.isEmpty)
    }

    @Test func decodesItemIDsAndCutText() throws {
        let json = """
            {"items":[{"position":3,"type":"command_execution","status":"completed","text":"$ ls","runId":"run-2",
             "itemId":"turn-item:1","textTruncated":true}],"recentRuns":[]}
            """
        let page = try JSONDecoder().decode(ThreadPage.self, from: Data(json.utf8))
        #expect(page.items.first?.itemID == "turn-item:1")
        #expect(page.items.first?.isCut == true)
    }
}
