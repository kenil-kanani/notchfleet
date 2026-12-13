import CoreGraphics
import Testing

@testable import NotchFleetKit

struct PeekEyesTests {
    @Test(arguments: EyeShape.allCases)
    func eyesStayInTheirBox(shape: EyeShape) {
        // Round eyes poke out a little past the box, as they do in the design.
        let box = CGRect(origin: .zero, size: PeekEyes.size).insetBy(dx: -1.5, dy: -1.5)
        #expect(box.contains(PeekEyes.path(for: shape).boundingBoxOfPath))
    }

    @Test(arguments: EyeShape.allCases)
    func eyesAreCenteredInTheirBox(shape: EyeShape) {
        let bounds = PeekEyes.path(for: shape).boundingBoxOfPath
        #expect(abs(bounds.midX - PeekEyes.size.width / 2) < 0.01)
    }

    @Test(arguments: EyeShape.allCases)
    func eachShapeDrawsTwoEyes(shape: EyeShape) {
        let path = PeekEyes.path(for: shape)
        // Nothing is drawn between the eyes.
        #expect(!path.contains(CGPoint(x: 8, y: 6)))
        #expect(!path.isEmpty)
    }

    @Test func roundEyesHavePupilsInTheMiddle() {
        let path = PeekEyes.path(for: .round)
        #expect(!path.contains(CGPoint(x: 2.5, y: 6.5)))
        #expect(!path.contains(CGPoint(x: 13.5, y: 6.5)))
        #expect(path.contains(CGPoint(x: 2.5, y: 3)))
    }

    @Test func glancingPupilsLookLeft() {
        let path = PeekEyes.path(for: .glance)
        #expect(!path.contains(CGPoint(x: 1.2, y: 6.5)))
        #expect(path.contains(CGPoint(x: 5, y: 6)))
    }

    @Test func closedEyesAreThinLines() {
        #expect(PeekEyes.path(for: .closed).boundingBoxOfPath.height < 2)
    }

    @Test func wideEyesAreTallerThanOpenEyes() {
        let wide = PeekEyes.path(for: .wide).boundingBoxOfPath
        let open = PeekEyes.path(for: .open).boundingBoxOfPath
        #expect(wide.height > open.height)
    }
}
