import CoreGraphics
import Testing

@testable import NotchFleetKit

struct NotchLayoutTests {
    /// A 13-inch MacBook Air: a 1470 × 956 pt screen with a 32 pt menu bar.
    private func air(origin: CGPoint = .zero, menuBar: CGFloat = 32) -> NotchLayout {
        NotchLayout(
            screenFrame: CGRect(origin: origin, size: CGSize(width: 1470, height: 956)),
            safeAreaTop: menuBar,
            leftAreaWidth: 642,
            rightAreaWidth: 642,
            menuBarHeight: menuBar
        )
    }

    @Test func findsTheNotch() {
        let layout = air()
        #expect(layout.hasNotch)
        #expect(layout.notchFrame == CGRect(x: 642, y: 924, width: 186, height: 32))
    }

    @Test func wingStartsUnderTheNotchAndReachesPastIt() throws {
        let layout = air()
        let notch = try #require(layout.notchFrame)
        #expect(layout.frame.minX == notch.maxX - NotchLayout.notchOverlap)
        #expect(layout.frame.maxX == notch.maxX + NotchLayout.wingWidth)
        #expect(layout.frame.minY == notch.minY)
        #expect(layout.frame.height == notch.height)
    }

    @Test func eyesSitEightPointsPastTheNotch() throws {
        let layout = air()
        let notch = try #require(layout.notchFrame)
        #expect(layout.frame.minX + layout.eyesOrigin.x == notch.maxX + 8)
        #expect(layout.eyesOrigin.y == 10)
    }

    @Test func eyesFitInsideTheWing() {
        let layout = air()
        #expect(layout.eyesOrigin.x + PeekEyes.size.width <= layout.frame.width - layout.bottomRightRadius)
    }

    @Test func eyesStayCenteredInATallerMenuBar() {
        #expect(air(menuBar: 38).eyesOrigin.y == 13)
    }

    @Test func followsTheScreenOnASecondDisplay() throws {
        let layout = air(origin: CGPoint(x: -1470, y: 200))
        let notch = try #require(layout.notchFrame)
        let screenTop: CGFloat = 200 + 956
        #expect(notch.minX == CGFloat(-1470 + 642))
        #expect(notch.maxY == screenTop)
        #expect(layout.frame.maxY == screenTop)
    }

    @Test func screenWithoutANotchGetsATabAtTheTopCenter() {
        let layout = NotchLayout(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            safeAreaTop: 0,
            leftAreaWidth: nil,
            rightAreaWidth: nil,
            menuBarHeight: 24
        )
        #expect(!layout.hasNotch)
        #expect(layout.notchFrame == nil)
        #expect(layout.frame == CGRect(x: 934, y: 1056, width: 52, height: 24))
        #expect(layout.eyesOrigin == CGPoint(x: 18, y: 6))
        #expect(layout.bottomLeftRadius == layout.bottomRightRadius)
    }

    @Test func hiddenMenuBarFallsBackToTheUsualHeight() {
        let layout = NotchLayout(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            safeAreaTop: 0,
            leftAreaWidth: nil,
            rightAreaWidth: nil,
            menuBarHeight: 0
        )
        #expect(layout.frame.height == NotchLayout.fallbackMenuBarHeight)
    }

    @Test func nonsenseNotchAreasCountAsNoNotch() {
        let layout = NotchLayout(
            screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            safeAreaTop: 32,
            leftAreaWidth: 800,
            rightAreaWidth: 800,
            menuBarHeight: 32
        )
        #expect(!layout.hasNotch)
    }
}
