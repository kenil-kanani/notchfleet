import AppKit
import SwiftUI

/// Opens the window that connects NotchFleet to T3 Code.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let connections: ConnectionManager
    private let preferences: Preferences
    private var window: NSWindow?
    private var model: OnboardingModel?

    init(connections: ConnectionManager, preferences: Preferences) {
        self.connections = connections
        self.preferences = preferences
    }

    var isOpen: Bool { window != nil }

    /// Shows the window. The welcome page only shows until someone gets past it once.
    func show(sample: String? = nil) {
        if let window {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = OnboardingModel(connections: connections, startsWithWelcome: !preferences.hasSeenWelcome)
        model.onFinish = { [weak self] in self?.window?.close() }
        #if DEBUG
            if let sample { model.showSample(sample) }
        #endif

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // The content runs under the title bar, so the window's frame is the view's size.
        let host = NSHostingController(rootView: OnboardingView(model: model))
        host.sizingOptions = []
        window.contentViewController = host
        window.setFrame(NSRect(origin: .zero, size: OnboardingView.size), display: false)
        window.title = "Connect to T3 Code"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(T3.surface)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        self.window = window
        self.model = model
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // Don't start in the address field. This Mac is picked, and typing there unpicks it.
        Task { @MainActor in window.makeFirstResponder(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        if let model {
            model.cancelApproval()
            if model.step > .welcome { preferences.hasSeenWelcome = true }
        }
        window = nil
        model = nil
    }
}
