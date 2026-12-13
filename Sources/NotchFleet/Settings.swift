import AppKit
import NotchFleetKit
import SwiftUI

/// Opens the Settings window, creating it the first time.
@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private var window: NSWindow?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SettingsView(preferences: preferences))
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.title = "NotchFleet Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Form {
            Section("Peek") {
                Picker(selection: $preferences.peekVisibility) {
                    ForEach(PeekVisibility.allCases, id: \.self) { visibility in
                        Text(visibility.title).tag(visibility)
                    }
                } label: {
                    Text("Show Peek in the notch")
                    Text(preferences.peekVisibility.detail)
                }
                Toggle(isOn: $preferences.peekAnimates) {
                    Text("Blink and look around")
                    Text("Turns off by itself with Reduce Motion or Low Power Mode")
                }
            }

            Section {
                LabeledContent("Version", value: Bundle.main.displayVersion)
                LabeledContent("Website") {
                    Link("notchfleet.app", destination: URL(string: "https://notchfleet.app")!)
                }
            } footer: {
                Text("Unofficial. Not affiliated with T3 Tools, Inc.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension Bundle {
    /// The version as people see it, like "0.1.0 (12)". Says "Development" when run with `swift run`.
    var displayVersion: String {
        guard let version = infoDictionary?["CFBundleShortVersionString"] as? String else {
            return "Development"
        }
        let build = infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}
