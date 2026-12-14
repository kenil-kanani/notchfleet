import Foundation
import Testing

@testable import NotchFleetKit

struct PeekTests {
    private func fleet(
        connection: FleetState.Connection = .connected,
        waiting: [AttentionItem.Kind] = [],
        running: Int = 0,
        result: FleetState.RunResult? = nil,
        presenting: Bool = false
    ) -> FleetState {
        var queue = AttentionQueue()
        for (index, kind) in waiting.enumerated() {
            queue.insert(
                AttentionItem(
                    id: "r\(index)",
                    threadID: "t\(index)",
                    kind: kind,
                    arrivedAt: Date(timeIntervalSince1970: Double(index))
                )
            )
        }
        return FleetState(
            connection: connection,
            attention: queue,
            runningThreads: running,
            unseenResult: result,
            isPresenting: presenting
        )
    }

    // MARK: Overall status

    @Test func idleWhenNothingIsGoingOn() {
        #expect(Peek.overallStatus(for: fleet()) == .idle)
    }

    @Test func workingWhileThreadsRun() {
        #expect(Peek.overallStatus(for: fleet(running: 2)) == .working)
    }

    @Test(arguments: [
        (AttentionItem.Kind.question, PeekStatus.question),
        (.approval, .approval),
        (.guestRequest, .guestRequest),
    ])
    func showsTheOldestRequest(kind: AttentionItem.Kind, status: PeekStatus) {
        #expect(Peek.overallStatus(for: fleet(waiting: [kind, .question], running: 1)) == status)
    }

    @Test func requestsComeBeforeAFailure() {
        #expect(Peek.overallStatus(for: fleet(waiting: [.approval], result: .failed)) == .approval)
    }

    @Test func aFailureComesBeforeWarnings() {
        #expect(Peek.overallStatus(for: fleet(connection: .limited, result: .failed)) == .failed)
    }

    @Test func warningsComeBeforeFinishedRuns() {
        #expect(Peek.overallStatus(for: fleet(connection: .signInEnding, result: .finished)) == .signInEnding)
        #expect(Peek.overallStatus(for: fleet(connection: .limited, running: 1)) == .limited)
    }

    @Test func finishedRunsShowUntilSeen() {
        #expect(Peek.overallStatus(for: fleet(running: 1, result: .finished)) == .done)
    }

    @Test(arguments: [
        (FleetState.Connection.signedOut, PeekStatus.signedOut),
        (.offline, .offline),
        (.t3CodeNotRunning, .t3CodeNotRunning),
    ])
    func losingTheConnectionComesFirst(connection: FleetState.Connection, status: PeekStatus) {
        #expect(Peek.overallStatus(for: fleet(connection: connection, waiting: [.question], result: .failed)) == status)
    }

    // MARK: Beside the notch

    @Test func hidesWhilePresenting() {
        let presenting = fleet(waiting: [.question], presenting: true)
        #expect(Peek.status(for: presenting, hovered: false, visibility: .always) == nil)
    }

    @Test func idleShowsOnlyWhenAlwaysVisible() {
        #expect(Peek.status(for: fleet(), hovered: false, visibility: .always) == .idle)
        #expect(Peek.status(for: fleet(), hovered: false, visibility: .whileWorking) == nil)
        #expect(Peek.status(for: fleet(), hovered: false, visibility: .whenNeeded) == nil)
    }

    @Test func workingHidesWhenOnlyShownWhenNeeded() {
        let working = fleet(running: 1)
        #expect(Peek.status(for: working, hovered: false, visibility: .whileWorking) == .working)
        #expect(Peek.status(for: working, hovered: false, visibility: .whenNeeded) == nil)
    }

    @Test(arguments: PeekVisibility.allCases)
    func somethingThatNeedsYouAlwaysShows(visibility: PeekVisibility) {
        #expect(Peek.status(for: fleet(waiting: [.question]), hovered: false, visibility: visibility) == .question)
        #expect(Peek.status(for: fleet(result: .failed), hovered: false, visibility: visibility) == .failed)
    }

    @Test func looksAtThePointerWhenHovered() {
        #expect(Peek.status(for: fleet(running: 1), hovered: true, visibility: .whileWorking) == .hovered)
        #expect(Peek.status(for: fleet(waiting: [.approval]), hovered: true, visibility: .always) == .approval)
    }

    // MARK: Looks

    @Test(arguments: PeekStatus.allCases)
    func everyStatusHasWords(status: PeekStatus) {
        #expect(!status.title.isEmpty)
        #expect(!status.summary.isEmpty)
    }

    @Test func onlyWorkingEyesDrift() {
        #expect(PeekStatus.allCases.filter(\.appearance.drifts) == [.working])
    }

    @Test func statusesThatNeedYouGlow() {
        for status in [PeekStatus.question, .approval, .guestRequest, .done, .failed, .limited] {
            #expect(status.appearance.glow != nil, "\(status) should glow")
        }
        for status in [PeekStatus.idle, .working, .signedOut, .offline] {
            #expect(status.appearance.glow == nil, "\(status) shouldn't glow")
        }
    }

    @Test func shutEyesDontBlink() {
        #expect(!PeekStatus.done.appearance.blinks)
        #expect(!PeekStatus.offline.appearance.blinks)
        #expect(PeekStatus.working.appearance.blinks)
    }

    @Test func colorsComeFromHex() {
        let color = PeekColor(hex: 0xFF8000)
        #expect(color.red == 1)
        #expect(abs(color.green - 128.0 / 255) < 0.0001)
        #expect(color.blue == 0)
    }

    // MARK: Launch options

    @Test func readsThePreviewOption() {
        #expect(LaunchOptions.previewStatus(in: ["NotchFleet", "--preview", "question"]) == .question)
        #expect(LaunchOptions.previewStatus(in: ["NotchFleet", "--preview", "nope"]) == nil)
        #expect(LaunchOptions.previewStatus(in: ["NotchFleet", "--preview"]) == nil)
        #expect(LaunchOptions.previewStatus(in: ["NotchFleet"]) == nil)
    }
}
