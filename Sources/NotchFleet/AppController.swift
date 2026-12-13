import AppKit
import NotchFleetKit

/// Owns the app's parts and wires them together.
@MainActor
final class AppController {
    private let model: AppModel
    private let settings: SettingsWindowController
    private let statusItem: StatusItemController
    private let peekPanel: PeekPanelController
    private var powerObserver: (any NSObjectProtocol)?

    init(arguments: [String]) {
        let preferences = Preferences()
        let model = AppModel(preferences: preferences)
        model.previewStatus = LaunchOptions.previewStatus(in: arguments)

        let settings = SettingsWindowController(preferences: preferences)
        self.model = model
        self.settings = settings
        statusItem = StatusItemController(model: model) { settings.show() }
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

    func showSettings() {
        settings.show()
    }
}
