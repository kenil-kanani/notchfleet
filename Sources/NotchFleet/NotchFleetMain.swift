import AppKit

@main
enum NotchFleetMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Out of the Dock until a window opens. Peek and the cards live in the notch.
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
        controller.showWindowsAtLaunch(arguments: CommandLine.arguments, launchedAtLogin: Self.launchedAtLogin)
    }

    /// Opening NotchFleet while it runs, from Finder, Spotlight or Launchpad, opens its window.
    /// It has no menu bar icon, so this is the way in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        controller?.showWindow()
        return false
    }

    /// Whether macOS opened NotchFleet as a login item, so it starts quietly in the notch.
    private static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
            event.eventID == kAEOpenApplication
        else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
