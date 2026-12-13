import AppKit

@main
enum NotchFleetMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // A menu bar app: no Dock icon and no main menu.
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = AppController(arguments: CommandLine.arguments)
        self.controller = controller
        controller.showOnboardingIfNeeded(arguments: CommandLine.arguments)
    }

    /// Opening the app again, from Finder or Spotlight, opens Settings. A menu bar app has
    /// no window of its own, so this is how people expect to find it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        controller?.showSettings()
        return false
    }
}
