import AppKit
import NotchFleetKit

/// The menu bar icon: Peek's eyes in the shape of the current status, plus the app menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let updater: Updater
    private let openSettings: @MainActor () -> Void
    private let connect: @MainActor () -> Void
    private let summaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let connectItem = NSMenuItem(title: "Connect to T3 Code…", action: nil, keyEquivalent: "")
    private let waitingItem = NSMenuItem(title: "Show What's Waiting", action: nil, keyEquivalent: "")
    private let installUpdateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let hasHiddenRequest: @MainActor () -> Bool
    private let showRequests: @MainActor () -> Void
    private var previewItems: [NSMenuItem] = []

    init(
        model: AppModel,
        updater: Updater,
        openSettings: @escaping @MainActor () -> Void,
        connect: @escaping @MainActor () -> Void,
        hasHiddenRequest: @escaping @MainActor () -> Bool,
        showRequests: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.updater = updater
        self.openSettings = openSettings
        self.connect = connect
        self.hasHiddenRequest = hasHiddenRequest
        self.showRequests = showRequests
        super.init()

        item.menu = makeMenu()
        trackChanges { [weak self] in
            guard let self else { return }
            render(status: model.menuBarStatus, preview: model.previewStatus)
            connectItem.isHidden = model.fleet.connection != .signedOut
            waitingItem.isHidden = !hasHiddenRequest()
            renderUpdate(version: updater.pendingVersion)
        }
    }

    private func render(status: PeekStatus, preview: PeekStatus?) {
        guard let button = item.button else { return }
        button.image = MenuBarIcon.image(for: status.appearance)
        button.toolTip = "NotchFleet: \(status.summary)"
        button.setAccessibilityLabel("NotchFleet, \(status.summary)")
        summaryItem.title = status.summary
        for menuItem in previewItems {
            menuItem.state = menuItem.representedObject as? String == preview?.rawValue ? .on : .off
        }
    }

    /// A scheduled check that found an update waits here instead of opening a window.
    private func renderUpdate(version: String?) {
        installUpdateItem.isHidden = version == nil
        installUpdateItem.title = version.map { "Install NotchFleet \($0)…" } ?? ""
    }

    /// Opening the menu counts as looking, so a failure no longer needs to show.
    func menuWillOpen(_ menu: NSMenu) {
        if model.fleet.unseenResult == .failed { model.fleet.unseenResult = nil }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        summaryItem.isEnabled = false
        menu.addItem(summaryItem)
        connectItem.action = #selector(connectToT3Code)
        connectItem.target = self
        menu.addItem(connectItem)
        // Brings back requests hidden with Later.
        waitingItem.action = #selector(showWaiting)
        waitingItem.target = self
        menu.addItem(waitingItem)
        installUpdateItem.action = #selector(checkForUpdates)
        installUpdateItem.target = self
        installUpdateItem.isHidden = true
        menu.addItem(installUpdateItem)
        menu.addItem(.separator())

        // Shows each of Peek's looks without waiting for agents to do something.
        let previewMenu = NSMenu()
        for status in PeekStatus.allCases {
            let menuItem = NSMenuItem(title: status.title, action: #selector(preview(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = status.rawValue
            previewMenu.addItem(menuItem)
            previewItems.append(menuItem)
        }
        previewMenu.addItem(.separator())
        let stop = NSMenuItem(title: "Stop Preview", action: #selector(stopPreview), keyEquivalent: "")
        stop.target = self
        previewMenu.addItem(stop)
        let previewItem = NSMenuItem(title: "Preview Peek", action: nil, keyEquivalent: "")
        previewItem.submenu = previewMenu
        menu.addItem(previewItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let about = NSMenuItem(title: "About NotchFleet", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        if updater.isAvailable {
            let check = NSMenuItem(
                title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
            check.target = self
            menu.addItem(check)
        }
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(title: "Quit NotchFleet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        )
        return menu
    }

    @objc private func preview(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String else { return }
        model.previewStatus = PeekStatus(rawValue: rawValue)
    }

    @objc private func stopPreview() {
        model.previewStatus = nil
    }

    @objc private func showWaiting() {
        showRequests()
    }

    @objc private func connectToT3Code() {
        connect()
    }

    @objc private func checkForUpdates() {
        updater.checkForUpdates()
    }

    @objc private func showSettings() {
        openSettings()
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: "Unofficial. Not affiliated with T3 Tools, Inc.",
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]
            )
        ])
    }
}

/// Draws the menu bar icon: the app icon, a dark squircle with Peek's eyes, at menu bar size.
/// The eyes take the current status's shape and color, so the icon still tells you what's
/// going on. While all is quiet it looks just like the app icon.
enum MenuBarIcon {
    private static let size = NSSize(width: 18, height: 18)
    private static let body = CGRect(x: 1, y: 1, width: 16, height: 16)
    /// The eyes' 16 × 12 pt box, scaled down to sit in the icon like the app icon's eyes.
    private static let eyeScale: CGFloat = 0.56

    static func image(for appearance: PeekAppearance) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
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

            // A thin light rim, so the icon holds its edge on a dark menu bar.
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
