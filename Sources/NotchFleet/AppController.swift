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
    private let questions: NotchCardController
    private let updater: Updater
    private var powerObserver: (any NSObjectProtocol)?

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
        let settings = SettingsWindowController(
            preferences: preferences, connections: connections, updater: updater
        ) {
            onboarding.show()
        }
        self.model = model
        self.connections = connections
        self.onboarding = onboarding
        self.settings = settings
        self.questions = questions
        self.updater = updater
        statusItem = StatusItemController(
            model: model,
            updater: updater,
            openSettings: { settings.show() },
            connect: { onboarding.show() },
            hasHiddenRequest: { questions.hasHiddenRequest },
            showRequests: { questions.showHiddenRequests() }
        )
        peekPanel = PeekPanelController(model: model)
        #if DEBUG
            sample?.start()
            if sample != nil, arguments.contains("--autoplay") { questions.autoplay() }
        #endif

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

    /// Opens the onboarding window when there's no sign-in yet. `--preview` and `--card` skip it.
    func showOnboardingIfNeeded(arguments: [String]) {
        #if DEBUG
            if let flag = arguments.firstIndex(of: "--onboarding"), arguments.indices.contains(flag + 1) {
                return onboarding.show(sample: arguments[flag + 1])
            }
        #endif
        if model.previewStatus == nil, !connections.staysConnected, connections.credential == nil {
            onboarding.show()
        }
    }

    func showSettings() {
        settings.show()
    }

    /// The value after a launch flag, like `--card single`.
    private static func option(_ flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
