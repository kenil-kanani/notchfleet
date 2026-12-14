import NotchFleetKit
import Testing

@Suite struct QuitConfirmationTests {
    @Test func asksWhenQuittingFromTheMenuOrTheDock() {
        #expect(QuitConfirmation.shouldAsk(source: .appMenu, asksBeforeQuitting: true))
        #expect(QuitConfirmation.shouldAsk(source: .dock, asksBeforeQuitting: true))
    }

    @Test func neverAsksOtherQuits() {
        // Logging out, updates, Homebrew and the General pane's Quit button must not hang.
        #expect(!QuitConfirmation.shouldAsk(source: .other, asksBeforeQuitting: true))
        #expect(!QuitConfirmation.shouldAsk(source: .other, asksBeforeQuitting: false))
    }

    @Test func theSettingTurnsItOff() {
        #expect(!QuitConfirmation.shouldAsk(source: .appMenu, asksBeforeQuitting: false))
        #expect(!QuitConfirmation.shouldAsk(source: .dock, asksBeforeQuitting: false))
    }

    @Test func dontAskAgainCountsForEitherDecision() {
        #expect(QuitConfirmation.stopsAsking(after: .quit, dontAskAgain: true))
        #expect(QuitConfirmation.stopsAsking(after: .closeWindow, dontAskAgain: true))
    }

    @Test func cancellingKeepsAsking() {
        #expect(!QuitConfirmation.stopsAsking(after: .cancel, dontAskAgain: true))
    }

    @Test func keepsAskingWithoutTheCheckbox() {
        #expect(!QuitConfirmation.stopsAsking(after: .quit, dontAskAgain: false))
        #expect(!QuitConfirmation.stopsAsking(after: .closeWindow, dontAskAgain: false))
    }
}
