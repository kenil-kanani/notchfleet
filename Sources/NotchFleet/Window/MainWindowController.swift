import AppKit
import NotchFleetKit
import SwiftUI

/// Shows one of NotchFleet's windows in front. NotchFleet joins the Dock first, with its
/// menus, so the window has an app to belong to even when macOS doesn't let NotchFleet take
/// focus, like right after a Keychain prompt. Closing the last window takes it out again.
@MainActor
func bringToFront(_ window: NSWindow) {
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
}

/// The parts of NotchFleet's window, in sidebar order.
enum WindowPane: String, CaseIterable, Identifiable {
    case general
    case t3Code
    case peek
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .t3Code: "T3 Code"
        case .peek: "Peek"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .t3Code: "server.rack"
        case .peek: "eyes"
        case .about: "info.circle"
        }
    }

    #if DEBUG
        /// Reads `--window <pane>`, which opens the window on a pane for screenshots.
        static func launchOption(in arguments: [String]) -> WindowPane? {
            guard let flag = arguments.firstIndex(of: "--window"), arguments.indices.contains(flag + 1) else {
                return nil
            }
            return WindowPane(rawValue: arguments[flag + 1])
        }
    #endif
}

/// Which pane the window shows. Kept outside the view so menu commands can switch it.
@MainActor
@Observable
final class WindowState {
    var pane: WindowPane = .general
}

/// What the window's panes read and act on.
@MainActor
struct WindowContext {
    let model: AppModel
    let preferences: Preferences
    let connections: ConnectionManager
    let updater: Updater
    let connect: @MainActor () -> Void
    let hasHiddenRequest: @MainActor () -> Bool
    let showRequests: @MainActor () -> Void
}

/// NotchFleet's only window. It opens when you open the app from Finder, Spotlight or
/// Launchpad, and holds everything there is to see and set. NotchFleet has no menu bar icon.
@MainActor
final class MainWindowController {
    static let size = NSSize(width: 820, height: 580)

    private let context: WindowContext
    private let state = WindowState()
    private(set) var window: NSWindow?

    init(context: WindowContext) {
        self.context = context
    }

    func show(pane: WindowPane? = nil) {
        if let pane { state.pane = pane }
        // Opening NotchFleet counts as looking, so a failed run no longer needs to show.
        if context.model.fleet.unseenResult == .failed { context.model.fleet.unseenResult = nil }
        let window = window ?? makeWindow()
        self.window = window
        bringToFront(window)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingController(rootView: MainWindowView(context: context, state: state))
        host.sizingOptions = []
        window.contentViewController = host
        window.contentMinSize = NSSize(width: 720, height: 460)
        window.title = "NotchFleet"
        // An empty unified toolbar makes the title bar 52 pt tall, like T3 Code's, so the
        // window buttons sit in the sidebar and line up with the pane's header.
        window.toolbar = NSToolbar(identifier: "NotchFleet")
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        // The content runs under the title bar, so the window's frame is the view's size.
        window.setFrame(NSRect(origin: .zero, size: Self.size), display: false)
        window.center()
        // Reopens where you left it, at the size you left it.
        window.setFrameAutosaveName("NotchFleetWindow")
        return window
    }
}
