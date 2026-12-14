import Foundation
import NotchFleetKit
import Testing

@Suite struct StarAskTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func days(_ count: Double) -> Date {
        now.addingTimeInterval(-count * 24 * 60 * 60)
    }

    @Test func waitsForRealUse() {
        #expect(!StarAsk.isDue(answersFromNotch: 0, firstLaunch: now, isSignedIn: true, wasAnswered: false, now: now))
        #expect(
            !StarAsk.isDue(answersFromNotch: 4, firstLaunch: days(6), isSignedIn: true, wasAnswered: false, now: now))
    }

    @Test func asksAfterFiveAnswers() {
        #expect(StarAsk.isDue(answersFromNotch: 5, firstLaunch: now, isSignedIn: true, wasAnswered: false, now: now))
    }

    @Test func asksAfterAWeekSignedIn() {
        #expect(
            StarAsk.isDue(answersFromNotch: 0, firstLaunch: days(7), isSignedIn: true, wasAnswered: false, now: now))
    }

    @Test func aWeekSignedOutIsNotEnough() {
        #expect(
            !StarAsk.isDue(answersFromNotch: 0, firstLaunch: days(30), isSignedIn: false, wasAnswered: false, now: now))
    }

    @Test func neverAsksTwice() {
        #expect(
            !StarAsk.isDue(answersFromNotch: 50, firstLaunch: days(30), isSignedIn: true, wasAnswered: true, now: now))
    }
}
