import AppKit
import NotchFleetKit

/// Draws the app icon, a dark squircle with Peek's eyes, at any size. The eyes take the current
/// status's shape and color, so the icon tells you what's going on. While all is quiet it
/// looks just like the app icon.
enum StatusIcon {
    /// The drawing is laid out on an 18 pt canvas and scaled to the size asked for.
    private static let canvas: CGFloat = 18
    private static let body = CGRect(x: 1, y: 1, width: 16, height: 16)
    /// The eyes' 16 × 12 pt box, scaled down to sit in the icon like the app icon's eyes.
    private static let eyeScale: CGFloat = 0.56

    static func image(for appearance: PeekAppearance, size side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: side / canvas, y: side / canvas)
            let shape = CGPath(
                roundedRect: body, cornerWidth: body.width * 0.25, cornerHeight: body.height * 0.25, transform: nil)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!

            // Black with a hint of blue-gray at the top, as in the app icon.
            context.saveGState()
            context.addPath(shape)
            context.clip()
            let fill = CGGradient(
                colorsSpace: space,
                colors: [cgColor(0x2A2B34), cgColor(0x0D0D10), cgColor(0x050506)] as CFArray,
                locations: [0, 0.55, 1])!
            context.drawLinearGradient(
                fill, start: CGPoint(x: body.midX, y: body.minY), end: CGPoint(x: body.midX, y: body.maxY), options: [])

            // Light pooling under the eyes: blue while all is well, the status color otherwise.
            let pool = appearance.glow.map(cgColor) ?? cgColor(0x3B82F6)
            let poolGradient = CGGradient(
                colorsSpace: space, colors: [pool.copy(alpha: 0.5)!, pool.copy(alpha: 0)!] as CFArray,
                locations: [0, 1])!
            context.saveGState()
            context.translateBy(x: body.midX, y: body.midY + 2.4)
            context.scaleBy(x: 6.7, y: 4)
            context.drawRadialGradient(
                poolGradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            context.restoreGState()

            // The eyes, in the status's shape and color.
            let eyes = PeekEyes.size
            context.translateBy(
                x: body.midX - eyes.width * eyeScale / 2,
                y: body.midY - eyes.height * eyeScale / 2 + 0.2)
            context.scaleBy(x: eyeScale, y: eyeScale)
            if let glow = appearance.glow {
                context.setShadow(offset: .zero, blur: 1.6, color: cgColor(glow))
            }
            context.addPath(PeekEyes.path(for: appearance.shape))
            context.setFillColor(cgColor(appearance.tint))
            context.fillPath()
            context.restoreGState()

            // A thin light rim, so the icon holds its edge on a dark background.
            context.addPath(shape)
            context.setStrokeColor(cgColor(0xFFFFFF).copy(alpha: 0.22)!)
            context.setLineWidth(0.5)
            context.strokePath()
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func cgColor(_ hex: UInt32) -> CGColor {
        cgColor(PeekColor(hex: hex))
    }

    private static func cgColor(_ color: PeekColor) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}
