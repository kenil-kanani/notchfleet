// Draws NotchFleet's app icon, Peek's two eyes glowing on black, at every size macOS
// needs, and packs them into Support/AppIcon.icns. Run it from the repository root:
//
//     swift scripts/make-icon.swift
//
// The icon is drawn in code so anyone can change it without design software. Shapes are
// laid out on a 100 × 100 grid with y pointing down. At 32 pt and below, the eyes are
// bigger and the glow has no blur, so they stay sharp in Finder lists and menus.

import AppKit
import UniformTypeIdentifiers

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
let output = URL(fileURLWithPath: "Support/AppIcon.icns")
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}

/// The macOS icon shape: a superellipse with continuous corners.
func squircle(_ rect: CGRect, exponent: CGFloat = 5, steps: Int = 720) -> CGPath {
    let path = CGMutablePath()
    for step in 0..<steps {
        let angle = 2 * CGFloat.pi * CGFloat(step) / CGFloat(steps)
        let (cosine, sine) = (cos(angle), sin(angle))
        let point = CGPoint(
            x: rect.midX + rect.width / 2 * copysign(pow(abs(cosine), 2 / exponent), cosine),
            y: rect.midY + rect.height / 2 * copysign(pow(abs(sine), 2 / exponent), sine)
        )
        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
}

struct Eyes {
    let width: CGFloat
    let height: CGFloat
    let centers: [CGFloat]
    let centerY: CGFloat

    static let large = Eyes(width: 15, height: 26.5, centers: [37, 63], centerY: 48)
    static let small = Eyes(width: 18, height: 31, centers: [34.5, 65.5], centerY: 49)

    var path: CGPath {
        let path = CGMutablePath()
        for centerX in centers {
            let rect = CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
            path.addRoundedRect(in: rect, cornerWidth: width / 2, cornerHeight: width / 2)
        }
        return path
    }
}

func drawIcon(pixels: Int, small: Bool) -> CGImage {
    let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let size = CGFloat(pixels)
    // Apple's icon grid: the shape takes 824 of 1024 px, leaving room for the shadow.
    let unit = size * 824 / 1024 / 100
    let margin = (size - 100 * unit) / 2
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: margin, y: margin)
    context.scaleBy(x: unit, y: unit)

    let body = squircle(CGRect(x: 0, y: 0, width: 100, height: 100))
    let eyes = small ? Eyes.small : Eyes.large

    // Shadow under the icon. Too small to see at 32 pt and below.
    if !small {
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -size * 0.012), blur: size * 0.025, color: color(0, alpha: 0.4))
        context.addPath(body)
        context.setFillColor(color(0x050506))
        context.fillPath()
        context.restoreGState()
    }

    context.saveGState()
    context.addPath(body)
    context.clip()

    // Black with a hint of blue-gray at the top.
    context.drawLinearGradient(
        gradient([(color(0x2A2B34), 0), (color(0x0D0D10), 0.55), (color(0x050506), 1)]),
        start: CGPoint(x: 50, y: 0),
        end: CGPoint(x: 50, y: 100),
        options: []
    )
    // A soft sheen from the top edge.
    context.drawRadialGradient(
        gradient([(color(0xFFFFFF, alpha: 0.09), 0), (color(0xFFFFFF, alpha: 0), 1)]),
        startCenter: CGPoint(x: 50, y: 0),
        startRadius: 0,
        endCenter: CGPoint(x: 50, y: 0),
        endRadius: 75,
        options: []
    )
    // Blue light pooling under the eyes.
    context.saveGState()
    context.translateBy(x: 50, y: eyes.centerY + 12)
    context.scaleBy(x: 42, y: 25)
    context.drawRadialGradient(
        gradient([(color(0x3B82F6, alpha: small ? 0.5 : 0.46), 0), (color(0x3B82F6, alpha: 0), 1)]),
        startCenter: .zero,
        startRadius: 0,
        endCenter: .zero,
        endRadius: 1,
        options: []
    )
    context.restoreGState()

    // A blurred blue halo around the eyes. The solid blue under it is covered by the eyes.
    if !small {
        context.saveGState()
        context.setShadow(offset: .zero, blur: 2 * 3.2 * unit, color: color(0x60A5FA))
        context.addPath(eyes.path)
        context.setFillColor(color(0x60A5FA, alpha: 0.8))
        context.fillPath()
        context.restoreGState()
    }

    context.addPath(eyes.path)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    context.restoreGState()

    // A thin light rim, so the icon holds its edge on a dark Dock.
    context.addPath(body)
    context.setStrokeColor(color(0xFFFFFF, alpha: 0.2))
    context.setLineWidth(small ? 1.1 : 0.8)
    context.strokePath()

    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(url.path)") }
}

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let image = drawIcon(pixels: points * scale, small: points <= 32)
        writePNG(image, to: iconset.appendingPathComponent(name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["--convert", "icns", iconset.path, "--output", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output.path)")
