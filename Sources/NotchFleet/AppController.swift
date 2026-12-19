import AppKit
import NotchFleetKit

/// Owns the app's parts and wires them together.
@MainActor
final class AppController {
    private let model: AppModel
    private let connections: ConnectionManager
    private let onboarding: OnboardingWindowController
    private let window: MainWindowController
    private let peekPanel: PeekPanelController
    private let questions: NotchCardController
    private let updater: Updater
    private var observers: [any NSObjectProtocol] = []
    /// Set while the app menu's Quit, or ⌘Q, is quitting, so `shouldTerminate` asks first.
    private var isQuittingFromMenu = false

    init(arguments: [String]) {
        let preferences = Preferences()
        let model = AppModel(preferences: preferences)
        model.previewStatus = LaunchOptions.previewStatus(in: arguments)

        #if DEBUG
            let sample = Self.option("--card", in: arguments).flatMap { SampleCards($0, model: model) }
        #else
            let sample: (any CardSource)? = nil
        #endif

        let connections = ConnectionManager(
            model: model, loadsSavedSignIn: model.previewStatus == nil && sample == nil, staysConnected: sample != nil)
        let questions = NotchCardController(model: model, source: sample ?? connections.fleet)
        let onboarding = OnboardingWindowController(connections: connections, preferences: preferences)
        let updater = Updater()
        let window = MainWindowController(
            context: WindowContext(
                model: model,
                preferences: preferences,
                connections: connections,
                updater: updater,
                connect: { onboarding.show() },
                hasHiddenRequest: { questions.hasHiddenRequest },
                showRequests: { questions.showHiddenRequests() }
            ))
        self.model = model
        self.connections = connections
        self.onboarding = onboarding
        self.window = window
        self.questions = questions
        self.updater = updater
        peekPanel = PeekPanelController(
            model: model, onHover: { questions.peekHovered($0) }, onClick: { questions.peekClicked() })
        var checkForUpdates: (@MainActor () -> Void)?
        if updater.isAvailable {
            checkForUpdates = { updater.checkForUpdates() }
        }
        NSApp.mainMenu = AppMenu.make(
            AppMenu.Actions(
                showWindow: { pane in window.show(pane: pane) },
                checkForUpdates: checkForUpdates,
                quit: { [weak self] in self?.quitFromMenu() }
            ))
        #if DEBUG
            sample?.start()
            if sample?.opensFleet == true { questions.peekClicked() }
            if let threadID = sample?.opensThread,
                let row = questions.card.fleet.rows.first(where: { $0.threadID == threadID })
            {
                questions.selectRow(row)
            }
            if sample != nil, arguments.contains("--autoplay") { questions.autoplay() }
        #endif

        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) {
                [weak model] _ in
                MainActor.assumeIsolated {
                    model?.isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
                }
            })
        // Windows NotchFleet doesn't open itself, like Sparkle's, join the Dock when they take
        // focus, and closing the last window leaves it.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    // After the window finishes closing, so it no longer counts as open.
                    Task { @MainActor in self?.updateDockPresence() }
                })
        }
    }

    /// What opens when NotchFleet starts: the onboarding window without a sign-in, otherwise
    /// NotchFleet's window, unless the Mac opened NotchFleet at login. `--preview` and
    /// `--card` open neither.
    func showWindowsAtLaunch(arguments: [String], launchedAtLogin: Bool) {
        #if DEBUG
            if let flag = arguments.firstIndex(of: "--onboarding"), arguments.indices.contains(flag + 1) {
                return onboarding.show(sample: arguments[flag + 1])
            }
            if let pane = WindowPane.launchOption(in: arguments) {
                window.show(pane: pane)
                // Shows the quit confirmation, as ⌘Q would.
                if arguments.contains("--quit") { Task { @MainActor in self.quitFromMenu() } }
                return
            }
        #endif
        guard model.previewStatus == nil, !connections.staysConnected else { return }
        if connections.credential == nil {
            onboarding.show()
        } else if !launchedAtLogin {
            window.show()
        }
    }

    /// Opening NotchFleet again, from Finder, Spotlight or Launchpad, opens its window.
    func showWindow() {
        if onboarding.isOpen {
            onboarding.show()
        } else {
            window.show()
        }
    }

    /// Whether NotchFleet may quit now. ⌘Q and the Dock's Quit ask first, because quitting
    /// stops Peek and the cards too. Nothing else asks, so logging out, installing an update
    /// and Homebrew never wait on a dialog.
    func shouldTerminate(quitFromDock: Bool) -> NSApplication.TerminateReply {
        let source: QuitConfirmation.Source = isQuittingFromMenu ? .appMenu : quitFromDock ? .dock : .other
        guard QuitConfirmation.shouldAsk(source: source, asksBeforeQuitting: model.preferences.asksBeforeQuitting)
        else { return .terminateNow }
        switch askBeforeQuitting() {
        case .quit:
            return .terminateNow
        case .closeWindow:
            window.window?.close()
            onboarding.close()
            return .terminateCancel
        case .cancel:
            return .terminateCancel
        }
    }

    private func quitFromMenu() {
        isQuittingFromMenu = true
        defer { isQuittingFromMenu = false }
        NSApp.terminate(nil)
    }

    private func askBeforeQuitting() -> QuitConfirmation.Choice {
        let alert = NSAlert()
        alert.messageText = "Quit NotchFleet?"
        alert.informativeText =
            "Peek and the notch cards stop until you open NotchFleet again. To keep them running, close the window instead."
        // Return closes the window, the choice that keeps NotchFleet working. Escape cancels.
        alert.addButton(withTitle: "Close Window")
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        NSApp.activate()
        let choice: QuitConfirmation.Choice =
            switch alert.runModal() {
            case .alertFirstButtonReturn: .closeWindow
            case .alertSecondButtonReturn: .quit
            default: .cancel
            }
        let dontAskAgain = alert.suppressionButton?.state == .on
        if QuitConfirmation.stopsAsking(after: choice, dontAskAgain: dontAskAgain) {
            model.preferences.asksBeforeQuitting = false
        }
        return choice
    }

    /// NotchFleet sits in the Dock, with its menus in the menu bar, only while one of its
    /// windows is open. Peek and the cards in the notch never put it there.
    private func updateDockPresence() {
        // A minimized window counts, so its tile stays in the Dock.
        let hasWindow = NSApp.windows.contains { window in
            (window.isVisible || window.isMiniaturized) && !(window is NSPanel) && window.styleMask.contains(.titled)
        }
        let policy: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if policy == .regular { NSApp.activate() }
    }

    /// The value after a launch flag, like `--card single`.
    private static func option(_ flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
