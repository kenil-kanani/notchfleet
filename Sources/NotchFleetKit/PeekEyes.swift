import CoreGraphics

/// The shapes Peek's eyes can take.
public enum EyeShape: String, CaseIterable, Sendable {
    /// Open capsules. Working or idle.
    case open
    /// Lowered and leaning in, looking at the pointer.
    case look
    /// Tall and wide open. A question.
    case wide
    /// Round with pupils. An approval.
    case round
    /// Round with pupils to one side, like someone's at the door. A guest request.
    case glance
    /// Upward arcs, smiling. Done.
    case happy
    /// `> <`. Failed.
    case wince
    /// Half shut. Rate limited or sign-in ending.
    case tired
    /// Flat lines. Signed out or offline.
    case closed
}

/// Draws Peek's eyes. Both eyes fit in a 16 × 12 pt box: the left eye spans x 0 to 5,
/// the right eye x 11 to 16. Coordinates have y pointing down, like SwiftUI.
public enum PeekEyes {
    /// The size of the box both eyes are drawn in, in points.
    public static let size = CGSize(width: 16, height: 12)

    private static let centers: [CGFloat] = [2.5, 13.5]

    /// A path to fill with the eye color. Lines are already turned into outlines and pupils
    /// are cut out, so one fill draws the whole shape.
    public static func path(for shape: EyeShape) -> CGPath {
        let fill = CGMutablePath()
        let pupils = CGMutablePath()

        for cx in centers {
            let isLeft = cx < size.width / 2
            switch shape {
            case .open:
                fill.addCapsule(CGRect(x: cx - 2.5, y: 2, width: 5, height: 8))
            case .look:
                let lean: CGFloat = isLeft ? 0.6 : -0.6
                fill.addCapsule(CGRect(x: cx - 2.5 + lean, y: 4.4, width: 5, height: 7.2))
            case .wide:
                fill.addCapsule(CGRect(x: cx - 3, y: 0.4, width: 6, height: 11))
            case .round, .glance:
                fill.addEllipse(in: CGRect(x: cx - 3.7, y: 6 - 3.7, width: 7.4, height: 7.4))
                let pupilX = shape == .glance ? cx - 1.3 : cx
                pupils.addEllipse(in: CGRect(x: pupilX - 1.6, y: 6.5 - 1.6, width: 3.2, height: 3.2))
            case .happy:
                let arc = CGMutablePath()
                arc.move(to: CGPoint(x: cx - 2.6, y: 7.6))
                arc.addQuadCurve(to: CGPoint(x: cx + 2.6, y: 7.6), control: CGPoint(x: cx, y: 2.2))
                fill.addPath(arc.outlined(width: 1.8))
            case .wince:
                let side: CGFloat = isLeft ? 1 : -1
                let chevron = CGMutablePath()
                chevron.addLines(between: [
                    CGPoint(x: cx - 2 * side, y: 3),
                    CGPoint(x: cx + 2 * side, y: 6),
                    CGPoint(x: cx - 2 * side, y: 9),
                ])
                fill.addPath(chevron.outlined(width: 1.7))
            case .tired:
                fill.move(to: CGPoint(x: cx - 2.8, y: 5.4))
                fill.addLine(to: CGPoint(x: cx + 2.8, y: 5.4))
                fill.addLine(to: CGPoint(x: cx + 2.8, y: 6.2))
                fill.addQuadCurve(to: CGPoint(x: cx, y: 9.6), control: CGPoint(x: cx + 2.8, y: 9.6))
                fill.addQuadCurve(to: CGPoint(x: cx - 2.8, y: 6.2), control: CGPoint(x: cx - 2.8, y: 9.6))
                fill.closeSubpath()
            case .closed:
                let line = CGMutablePath()
                line.move(to: CGPoint(x: cx - 2.8, y: 7))
                line.addLine(to: CGPoint(x: cx + 2.8, y: 7))
                fill.addPath(line.outlined(width: 1.7))
            }
        }

        return pupils.isEmpty ? fill : fill.subtracting(pupils)
    }
}

extension CGMutablePath {
    fileprivate func addCapsule(_ rect: CGRect) {
        let radius = min(rect.width, rect.height) / 2
        addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
    }
}

extension CGPath {
    fileprivate func outlined(width: CGFloat) -> CGPath {
        copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }
}
