import AppKit
import NotchFleetKit
import SwiftUI

/// Where a card hangs from: the notch, or Peek's tab on a screen without one.
struct CardAnchor: Equatable {
    /// The shape the card grows out of and folds back into.
    var notchSize: CGSize
    /// The middle of the notch, in screen coordinates.
    var centerX: CGFloat
    /// The top of the screen.
    var top: CGFloat

    static let fallback = CardAnchor(notchSize: CGSize(width: 185, height: 32), centerX: 0, top: 0)

    init(notchSize: CGSize, centerX: CGFloat, top: CGFloat) {
        self.notchSize = notchSize
        self.centerX = centerX
        self.top = top
    }

    init(layout: NotchLayout, screen: NSScreen) {
        let shape = layout.notchFrame ?? layout.frame
        self.init(notchSize: shape.size, centerX: shape.midX, top: screen.frame.maxY)
    }
}

/// A borderless panel that hangs from the notch. It never takes focus when it appears, so
/// whatever you're typing keeps going. Clicking it lets you pick and type.
final class NotchCardPanel: NSPanel {
    convenience init() {
        self.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Peek sits one level up, so its eyes show in the card's top strip.
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        // No shadow, so the card reads as the notch grown, not a window over the menu bar.
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Takes the first click, so picking an option works without clicking twice.
private final class CardHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Places the card panel, sizes it to the card, and handles its keys.
@MainActor
final class NotchCardPanelController {
    /// How long the card takes to fold back into the notch. Matches the fold in
    /// `NotchCardView`, with a little room to settle.
    private static let foldTime: Duration = .milliseconds(480)
    /// How long the shape takes to settle after a size change.
    private static let settleTime: Duration = .milliseconds(460)
    /// Clear room around the card, so the shape's spring can overshoot without being cut.
    private static let overshootRoom: CGFloat = 12

    private let panel = NotchCardPanel()
    private let card: NotchCard
    private unowned let controller: NotchCardController
    private var cardSize: CGSize = .zero
    private var keyMonitor: Any?
    private var hiding: Task<Void, Never>?
    private var settling: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?

    init(card: NotchCard, controller: NotchCardController) {
        self.card = card
        self.controller = controller
        let host = CardHostingView(
            rootView: NotchCardView(card: card, controller: controller) { [weak self] size in
                self?.cardDidResize(size)
            }
        )
        host.sizingOptions = []
        panel.contentView = host

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    func show() {
        hiding?.cancel()
        hiding = nil
        panel.ignoresMouseEvents = false
        if let screen = NSScreen.peekScreen {
            card.anchor = CardAnchor(layout: NotchLayout(screen: screen), screen: screen)
        }
        if !panel.isVisible {
            place(size: card.anchor.notchSize)
            panel.orderFrontRegardless()
        }
        // Nothing takes the keyboard until you click.
        if !panel.isKeyWindow { panel.makeFirstResponder(nil) }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let key = (code: event.keyCode, modifiers: event.modifierFlags, window: event.windowNumber)
                let handled = MainActor.assumeIsolated {
                    guard let self, key.window == self.panel.windowNumber else { return false }
                    return self.handle(keyCode: key.code, modifiers: key.modifiers)
                }
                return handled ? nil : event
            }
        }
    }

    /// Waits for the card to fold into the notch, then takes the panel away and calls
    /// `completion`. Showing again before then cancels both.
    func hide(then completion: @escaping @MainActor () -> Void = {}) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        // Give the keyboard back, and let clicks through to the menu bar while it folds.
        if panel.isKeyWindow { panel.makeFirstResponder(nil) }
        panel.ignoresMouseEvents = true
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: Self.foldTime)
            guard !Task.isCancelled, let self else { return }
            panel.orderOut(nil)
            cardSize = .zero
            completion()
        }
    }

    // MARK: Size and place

    /// The card grows at once, so its shape has room to animate, and shrinks once it settles.
    private func cardDidResize(_ size: CGSize) {
        let grows = size.width > cardSize.width || size.height > cardSize.height
        cardSize = size
        settling?.cancel()
        if grows { place() }
        settling = Task { [weak self] in
            try? await Task.sleep(for: Self.settleTime)
            guard !Task.isCancelled, let self else { return }
            place()
        }
    }

    private func place(size: CGSize? = nil) {
        let anchor = card.anchor
        let size = size ?? cardSize
        let width = (max(size.width, anchor.notchSize.width) + Self.overshootRoom * 2).rounded(.up)
        let height = (max(size.height, anchor.notchSize.height) + Self.overshootRoom).rounded(.up)
        let frame = CGRect(
            x: (anchor.centerX - width / 2).rounded(), y: anchor.top - height, width: width, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    // MARK: Keys

    /// Number keys pick options, ⌥ and a number while typing. Return goes on, Esc is Later
    /// for a request and Dismiss for a result.
    private func handle(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        let modifiers = modifiers.intersection([.command, .option, .control, .shift])
        let isTyping = panel.firstResponder is NSTextView
        switch keyCode {
        case 53:  // Esc stops typing first, then hides the card.
            if isTyping {
                panel.makeFirstResponder(nil)
                card.isTyping = false
            } else {
                controller.dismiss()
            }
            return true
        case 36, 76:  // Return and Enter. Shift or ⌥ with Return adds a line while typing.
            guard modifiers.isEmpty else { return false }
            controller.primaryAction()
            return true
        default:
            break
        }
        guard let number = Self.digit(forKeyCode: keyCode) else { return false }
        if isTyping ? modifiers == .option : modifiers.isEmpty {
            controller.pick(number: number)
            return true
        }
        return false
    }

    /// The digit on the key, by its position, so ⌥ shortcuts work on every keyboard layout.
    private static func digit(forKeyCode keyCode: UInt16) -> Int? {
        [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9][keyCode]
    }
}
