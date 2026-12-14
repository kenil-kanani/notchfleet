import AppKit
import NotchFleetKit
import SwiftUI

/// Opens the Settings window, creating it the first time.
@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private let connections: ConnectionManager
    private let updater: Updater
    private let connect: @MainActor () -> Void
    private var window: NSWindow?

    init(
        preferences: Preferences, connections: ConnectionManager, updater: Updater,
        connect: @escaping @MainActor () -> Void
    ) {
        self.preferences = preferences
        self.connections = connections
        self.updater = updater
        self.connect = connect
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(
            rootView: SettingsView(
                preferences: preferences, connections: connections, updater: updater, connect: connect)
        )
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
    let connections: ConnectionManager
    let updater: Updater
    let connect: @MainActor () -> Void

    var body: some View {
        Form {
            T3CodeSection(connections: connections, connect: connect)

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

            UpdatesSection(updater: updater)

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

/// Sparkle's update settings. Development builds can't update, so they say so instead.
private struct UpdatesSection: View {
    @Bindable var updater: Updater

    var body: some View {
        Section("Updates") {
            if updater.isAvailable {
                Toggle(isOn: $updater.automaticallyChecks) {
                    Text("Check for updates automatically")
                    Text("Asks GitHub once a day, sharing only the app's version")
                }
                Toggle("Download and install updates automatically", isOn: $updater.automaticallyDownloads)
                    .disabled(!updater.automaticallyChecks)
                LabeledContent("Updates") {
                    Button("Check Now") { updater.checkForUpdates() }
                }
            } else {
                Text("Development builds don't update themselves.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The sign-in to T3 Code: which machine, how it's doing, and ways to sign in or out.
private struct T3CodeSection: View {
    let connections: ConnectionManager
    let connect: @MainActor () -> Void
    @State private var isConfirmingSignOut = false

    var body: some View {
        Section("T3 Code") {
            if let credential = connections.credential {
                LabeledContent {
                    status
                } label: {
                    Text(credential.machineName)
                    Text(details(of: credential))
                }
                LabeledContent("Access", value: credential.access.title)
                LabeledContent(
                    credential.isExpired(at: .now) ? "Sign-in ended" : "Sign-in ends",
                    value: credential.expiresAt.formatted(date: .abbreviated, time: .omitted)
                )
                HStack {
                    Spacer()
                    Button("Sign Out…") { isConfirmingSignOut = true }
                    Button("Sign In Again…", action: connect)
                }
            } else {
                LabeledContent {
                    Button("Connect…", action: connect)
                } label: {
                    Text("Not connected")
                    Text("Sign in to T3 Code so Peek can tell you when agents need you")
                }
            }
        }
        .confirmationDialog(
            "Sign out of T3 Code on \(connections.credential?.machineName ?? "this machine")?",
            isPresented: $isConfirmingSignOut
        ) {
            Button("Sign Out", role: .destructive) {
                Task { await connections.signOut() }
            }
        } message: {
            Text("Peek stops showing what your agents are doing until you sign in again.")
        }
    }

    private func details(of credential: T3Credential) -> String {
        let version = credential.machine.map { "T3 Code \($0.serverVersion)" } ?? "T3 Code"
        return "\(version) · \(credential.address.displayName)"
    }

    private var status: some View {
        let (text, color): (String, Color) =
            switch connections.status {
            case .connected: ("Connected", .green)
            case .signInEnding: ("Sign-in ends soon", .orange)
            case .limited: ("Limited", .orange)
            case .signedOut: ("Signed out", .red)
            case .offline: ("Can't reach it", .secondary)
            case .t3CodeNotRunning: ("T3 Code isn't running", .secondary)
            }
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).foregroundStyle(.secondary)
        }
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
