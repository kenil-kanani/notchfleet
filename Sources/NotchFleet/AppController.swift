import AppKit
import NotchFleetKit

/// Owns the app's parts and wires them together.
@MainActor
final class AppController {
    private let model: AppModel
    private let connections: ConnectionManager
    private let onboarding: OnboardingWindowController
    private let settings: SettingsWindowController
    private let statusItem: StatusItemController
    private let peekPanel: PeekPanelController
    private var powerObserver: (any NSObjectProtocol)?

    init(arguments: [String]) {
        let preferences = Preferences()
        let model = AppModel(preferences: preferences)
        model.previewStatus = LaunchOptions.previewStatus(in: arguments)

        let connections = ConnectionManager(model: model, loadsSavedSignIn: model.previewStatus == nil)
        let onboarding = OnboardingWindowController(connections: connections, preferences: preferences)
        let settings = SettingsWindowController(preferences: preferences, connections: connections) {
            onboarding.show()
        }
        self.model = model
        self.connections = connections
        self.onboarding = onboarding
        self.settings = settings
        statusItem = StatusItemController(
            model: model,
            openSettings: { settings.show() },
            connect: { onboarding.show() }
        )
        peekPanel = PeekPanelController(model: model)

        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            MainActor.assumeIsolated {
                model?.isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    /// Opens the onboarding window when there's no sign-in yet. `--preview` skips it.
    func showOnboardingIfNeeded(arguments: [String]) {
        #if DEBUG
            if let flag = arguments.firstIndex(of: "--onboarding"), arguments.indices.contains(flag + 1) {
                return onboarding.show(sample: arguments[flag + 1])
            }
        #endif
        if model.previewStatus == nil, connections.credential == nil {
            onboarding.show()
        }
    }

    func showSettings() {
        settings.show()
    }
}
