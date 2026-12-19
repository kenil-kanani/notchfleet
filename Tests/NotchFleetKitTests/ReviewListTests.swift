import Foundation
import Testing

@testable import NotchFleetKit

struct ReviewListTests {
    private let start = Date(timeIntervalSince1970: 1_797_148_800)

    private func run(_ thread: String, _ result: FleetState.RunResult = .finished, after seconds: TimeInterval = 0)
        -> EndedRun
    {
        EndedRun(threadID: thread, runID: "\(thread)-run", result: result, endedAt: start + seconds)
    }

    @Test func listsTheNewestFirst() {
        var list = ReviewList()
        list.add(run("a"))
        list.add(run("b", .failed, after: 10))
        #expect(list.runs.map(\.threadID) == ["b", "a"])
        #expect(list.contains(threadID: "a"))
        #expect(!list.contains(threadID: "c"))
    }

    @Test func keepsOnlyEachThreadsLatestRun() {
        var list = ReviewList()
        list.add(run("a"))
        list.add(run("b", after: 5))
        list.add(run("a", .failed, after: 10))
        #expect(list.runs == [run("a", .failed, after: 10), run("b", after: 5)])
    }

    @Test func dropsTheOldestPastTheLimit() {
        var list = ReviewList()
        for index in 0...ReviewList.limit { list.add(run("t\(index)", after: Double(index))) }
        #expect(list.runs.count == ReviewList.limit)
        #expect(!list.contains(threadID: "t0"))
    }

    @Test func removesOneOrAll() {
        var list = ReviewList()
        list.add(run("a"))
        list.add(run("b"))
        list.remove(threadID: "a")
        #expect(list.runs.map(\.threadID) == ["b"])
        list.removeAll()
        #expect(list.isEmpty)
    }

    @Test func dropsARunOnceItsThreadStartsAnother() {
        var list = ReviewList()
        list.add(run("a"))
        list.add(run("b"))
        list.prune(
            activeThreads: [ThreadSummary(threadID: "a", status: .running, latestRunID: "a-next-run")], at: start)
        #expect(list.runs.map(\.threadID) == ["b"])
    }

    @Test func keepsARunWhileTheListStillShowsIt() {
        var list = ReviewList()
        list.add(run("a"))
        // The list can lag a moment behind the event that said the run ended.
        list.prune(activeThreads: [ThreadSummary(threadID: "a", status: .running, latestRunID: "a-run")], at: start)
        list.prune(activeThreads: [ThreadSummary(threadID: "a", status: .running)], at: start)
        #expect(list.runs.map(\.threadID) == ["a"])
    }

    @Test func dropsRunsThatWaitedTooLong() {
        var list = ReviewList()
        list.add(run("old"))
        list.add(run("new", after: ReviewList.keepFor))
        list.prune(activeThreads: [], at: start + ReviewList.keepFor + 1)
        #expect(list.runs.map(\.threadID) == ["new"])
    }
}
