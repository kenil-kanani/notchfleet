import AppKit
import NotchFleetKit
import SwiftUI

/// A borderless panel beside the notch that holds Peek. It never takes focus. It takes the
/// pointer only while Peek shows, so the menu bar under an empty panel keeps working.
final class PeekPanel: NSPanel {
    convenience init() {
        self.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Above the menu bar, so Peek can sit in it, and above cards in the notch, so its
        // eyes show in their top strip.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes the first click, so clicking Peek works without NotchFleet being active.
private final class PeekHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the panel on the right screen, in the right place.
@MainActor
final class PeekPanelController {
    private let panel = PeekPanel()
    private let model: AppModel
    private var screenObserver: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - onHover: The pointer came onto Peek or left it.
    ///   - onClick: Peek was clicked.
    init(
        model: AppModel, onHover: @escaping (Bool) -> Void = { _ in }, onClick: @escaping () -> Void = {}
    ) {
        self.model = model

        let host = PeekHostingView(rootView: PeekView(model: model, onHover: onHover, onClick: onClick))
        host.sizingOptions = []
        panel.contentView = host

        trackChanges { [weak self] in
            let isHidden = model.peekStatus == nil
            self?.panel.ignoresMouseEvents = isHidden
            // A Peek that slides away under the pointer never hears it leave.
            if isHidden, model.isPeekHovered { Task { @MainActor in onHover(false) } }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLayout() }
        }
        updateLayout()
    }

    private func updateLayout() {
        guard let screen = NSScreen.peekScreen else {
            model.layout = nil
            panel.orderOut(nil)
            return
        }
        let layout = NotchLayout(screen: screen)
        model.layout = layout
        panel.setFrame(layout.frame, display: true)
        panel.orderFrontRegardless()
    }
}

extension NSScreen {
    /// The screen Peek lives on: the one with a notch if there is one, otherwise the main screen.
    static var peekScreen: NSScreen? {
        screens.first { $0.auxiliaryTopRightArea != nil } ?? main
    }
}

extension NotchLayout {
    init(screen: NSScreen) {
        self.init(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
            rightAreaWidth: screen.auxiliaryTopRightArea?.width,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY
        )
    }
}
