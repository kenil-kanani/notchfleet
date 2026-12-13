import AppKit
import NotchFleetKit

/// The menu bar icon: Peek's eyes in the shape of the current status, plus the app menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let openSettings: @MainActor () -> Void
    private let connect: @MainActor () -> Void
    private let summaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let connectItem = NSMenuItem(title: "Connect to T3 Code…", action: nil, keyEquivalent: "")
    private var previewItems: [NSMenuItem] = []

    init(
        model: AppModel,
        openSettings: @escaping @MainActor () -> Void,
        connect: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.openSettings = openSettings
        self.connect = connect
        super.init()

        item.menu = makeMenu()
        trackChanges { [weak self] in
            guard let self else { return }
            render(status: model.menuBarStatus, preview: model.previewStatus)
            connectItem.isHidden = model.fleet.connection != .signedOut
        }
    }

    private func render(status: PeekStatus, preview: PeekStatus?) {
        guard let button = item.button else { return }
        button.image = MenuBarIcon.image(for: status.appearance.shape)
        button.toolTip = "NotchFleet: \(status.summary)"
        button.setAccessibilityLabel("NotchFleet, \(status.summary)")
        summaryItem.title = status.summary
        for menuItem in previewItems {
            menuItem.state = menuItem.representedObject as? String == preview?.rawValue ? .on : .off
        }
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

    @objc private func connectToT3Code() {
        connect()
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

/// Draws the menu bar icon as a template image, so macOS tints it to match the menu bar.
enum MenuBarIcon {
    static func image(for shape: EyeShape) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // The eyes are 16 × 12. Nudge and grow them a little so they sit centered and read well.
            context.translateBy(x: 0.2, y: 2.4)
            context.scaleBy(x: 1.1, y: 1.1)
            context.addPath(PeekEyes.path(for: shape))
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
