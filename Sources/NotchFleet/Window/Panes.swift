import AppKit
import NotchFleetKit
import SwiftUI

// MARK: General

/// What NotchFleet is doing right now, updates, and quitting.
struct GeneralPane: View {
    let context: WindowContext

    var body: some View {
        @Bindable var preferences = context.preferences
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "General", detail: "What NotchFleet is doing, and how it stays up to date.")
            if isStarAskDue {
                StarAskBanner(preferences: context.preferences)
                    .transition(.opacity)
            }
            SettingsGroup(title: "Now") { StatusRow(context: context) }
            UpdatesGroup(updater: context.updater)
            SettingsGroup {
                SettingsRow(title: "Ask before quitting", detail: "When you press ⌘Q or quit from the Dock") {
                    Toggle("Ask before quitting", isOn: $preferences.asksBeforeQuitting)
                        .toggleStyle(T3SwitchStyle())
                }
                RowDivider()
                SettingsRow(
                    title: "Quit NotchFleet",
                    detail: "Peek and cards stop until you open NotchFleet again"
                ) {
                    Button("Quit") { NSApp.terminate(nil) }
                        .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
                }
            }
        }
    }
}

extension GeneralPane {
    private var isStarAskDue: Bool {
        let preferences = context.preferences
        return StarAsk.isDue(
            answersFromNotch: preferences.answersFromNotch,
            firstLaunch: preferences.firstLaunch,
            isSignedIn: context.connections.credential != nil,
            wasAnswered: preferences.hasAnsweredStarAsk
        )
    }
}

/// Asks once for a star on GitHub. Either button puts it away for good.
private struct StarAskBanner: View {
    let preferences: Preferences

    var body: some View {
        RowLayout {
            HStack(spacing: 12) {
                Image(systemName: "star.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(T3.amber)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(T3.amber.opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enjoying NotchFleet?")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(T3.text)
                    Text("A star on GitHub helps other T3 Code users find it.")
                        .font(.system(size: 12))
                        .foregroundStyle(T3.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } controls: {
            Button("Not Now") { answer() }
                .buttonStyle(T3ButtonStyle(kind: .ghost, isCompact: true))
            Button {
                NSWorkspace.shared.open(StarAsk.repository)
                answer()
            } label: {
                Label("Star on GitHub", systemImage: "star")
            }
            .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
    }

    private func answer() {
        withAnimation(.easeOut(duration: 0.2)) { preferences.hasAnsweredStarAsk = true }
    }
}

/// Peek's status in the app icon, what it means, and the one thing worth doing about it.
private struct StatusRow: View {
    let context: WindowContext

    var body: some View {
        let status = context.model.overallStatus
        RowLayout {
            HStack(spacing: 12) {
                Image(nsImage: StatusIcon.image(for: status.appearance, size: 36))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.summary)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(T3.text)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(T3.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } controls: {
            action
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var detail: String {
        let fleet = context.model.fleet
        let machine = context.connections.credential?.machineName ?? "T3 Code"
        switch fleet.connection {
        case .signedOut: return "Sign in to T3 Code so Peek can follow your agents"
        case .t3CodeNotRunning: return "Open T3 Code and NotchFleet reconnects by itself"
        case .offline: return "NotchFleet keeps trying to reach \(machine)"
        case .connected, .signInEnding, .limited:
            let running =
                switch fleet.runningThreads {
                case 0: "No threads running"
                case 1: "1 thread running"
                case let count: "\(count) threads running"
                }
            return "\(running) on \(machine)"
        }
    }

    @ViewBuilder private var action: some View {
        if context.model.fleet.connection == .signedOut {
            Button("Connect…", action: context.connect)
                .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
        } else if context.hasHiddenRequest() {
            // Brings back requests hidden with Later.
            Button("Show What's Waiting", action: context.showRequests)
                .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
        }
    }
}

/// Sparkle's update settings. Development builds can't update, so they say so instead.
private struct UpdatesGroup: View {
    @Bindable var updater: Updater

    var body: some View {
        SettingsGroup(title: "Updates") {
            if updater.isAvailable {
                if let version = updater.pendingVersion {
                    SettingsRow(title: "NotchFleet \(version) is ready", detail: "See what's new and install it") {
                        Button("Install…") { updater.checkForUpdates() }
                            .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
                    }
                    RowDivider()
                }
                SettingsRow(
                    title: "Check for updates automatically",
                    detail: "Asks GitHub once a day, sharing only the app's version"
                ) {
                    Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                        .toggleStyle(T3SwitchStyle())
                }
                RowDivider()
                SettingsRow(title: "Download and install updates automatically") {
                    Toggle("Download and install updates automatically", isOn: $updater.automaticallyDownloads)
                        .toggleStyle(T3SwitchStyle())
                        .disabled(!updater.automaticallyChecks)
                }
                RowDivider()
                SettingsRow(title: "Version", detail: Bundle.main.displayVersion) {
                    Button("Check Now") { updater.checkForUpdates() }
                        .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
                }
            } else {
                SettingsRow(
                    title: "Version",
                    detail: "\(Bundle.main.displayVersion). Development builds don't update themselves."
                ) {}
            }
        }
    }
}

// MARK: T3 Code

/// The sign-in to T3 Code: which machine, how it's doing, and ways to sign in or out.
struct T3CodePane: View {
    let context: WindowContext
    @State private var isConfirmingSignOut = false

    private var connections: ConnectionManager { context.connections }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(
                title: "T3 Code",
                detail:
                    "NotchFleet follows your agents through T3 Code's documented MCP connection, after you approve it in T3 Code."
            )
            if let credential = connections.credential {
                SettingsGroup(title: "Machine") {
                    machineRow(credential)
                    RowDivider()
                    SettingsRow(title: "Access", detail: credential.access.detail) {
                        Text(credential.access.title)
                            .font(.system(size: 13))
                            .foregroundStyle(T3.muted)
                    }
                    RowDivider()
                    SettingsRow(
                        title: credential.isExpired(at: .now) ? "Sign-in ended" : "Sign-in ends",
                        detail: "T3 Code sign-ins last 30 days. Sign in again any time to start a new one."
                    ) {
                        Text(credential.expiresAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.system(size: 13))
                            .foregroundStyle(T3.muted)
                    }
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Sign Out…") { isConfirmingSignOut = true }
                        .buttonStyle(T3ButtonStyle(kind: .ghost, isCompact: true))
                    Button("Sign In Again…", action: context.connect)
                        .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
                }
            } else {
                SettingsGroup {
                    SettingsRow(
                        title: "Not connected",
                        detail: "Sign in to T3 Code so Peek can tell you when agents need you"
                    ) {
                        Button("Connect…", action: context.connect)
                            .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
                    }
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

    private func machineRow(_ credential: T3Credential) -> some View {
        let version = credential.machine.map { "T3 Code \($0.serverVersion)" } ?? "T3 Code"
        return RowLayout {
            HStack(spacing: 12) {
                Image(systemName: credential.address.isLoopback ? "laptopcomputer" : "server.rack")
                    .font(.system(size: 15))
                    .foregroundStyle(T3.muted)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(credential.machineName).font(.system(size: 14, weight: .medium)).foregroundStyle(T3.text)
                    Text("\(version) · \(credential.address.displayName)")
                        .font(.system(size: 12))
                        .foregroundStyle(T3.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } controls: {
            connectionBadge
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var connectionBadge: some View {
        let (text, color): (String, Color?) =
            switch connections.status {
            case .connected: ("Connected", T3.green)
            case .signInEnding: ("Sign-in ends soon", T3.amber)
            case .limited: ("Limited", T3.amber)
            case .signedOut: ("Signed out", T3.red)
            case .offline: ("Can't reach it", nil)
            case .t3CodeNotRunning: ("T3 Code isn't running", nil)
            }
        return T3Badge(text: text, color: color)
    }
}

// MARK: Peek

/// Where Peek shows, whether it moves, and a way to see each of its looks.
struct PeekPane: View {
    let context: WindowContext

    var body: some View {
        @Bindable var preferences = context.preferences
        @Bindable var model = context.model
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(
                title: "Peek",
                detail: "The eyes beside the notch. Their shape and color tell you how your agents are doing."
            )
            SettingsGroup(title: "Peek") {
                SettingsRow(title: "Show Peek in the notch", detail: preferences.peekVisibility.detail) {
                    T3Select(
                        selection: $preferences.peekVisibility,
                        options: PeekVisibility.allCases,
                        title: \.title
                    )
                }
                RowDivider()
                SettingsRow(
                    title: "Blink and look around",
                    detail: "Turns off by itself with Reduce Motion or Low Power Mode"
                ) {
                    Toggle("Blink and look around", isOn: $preferences.peekAnimates)
                        .toggleStyle(T3SwitchStyle())
                }
            }
            SettingsGroup(title: "Preview") {
                SettingsRow(
                    title: "Show a look",
                    detail:
                        "Peek keeps it beside the notch until you pick Off, so you can see every state without waiting for your agents"
                ) {
                    T3Select(
                        selection: $model.previewStatus,
                        options: [nil] + PeekStatus.allCases.filter { $0 != .hovered }.map(Optional.some),
                        title: { $0?.title ?? "Off" }
                    )
                }
            }
        }
    }
}

// MARK: About

struct AboutPane: View {
    private static let repository = StarAsk.repository

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("NotchFleet")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(T3.text)
                    Text("Version \(Bundle.main.displayVersion)")
                        .font(.system(size: 13))
                        .foregroundStyle(T3.muted)
                        .textSelection(.enabled)
                    Text("Answer your T3 Code agents from the MacBook notch.")
                        .font(.system(size: 13))
                        .foregroundStyle(T3.muted)
                }
            }
            SettingsGroup {
                LinkRow(
                    title: "Star on GitHub", detail: "Helps other T3 Code users find NotchFleet",
                    url: Self.repository)
                RowDivider()
                LinkRow(title: "Website", detail: "notchfleet.app", url: URL(string: "https://notchfleet.app")!)
                RowDivider()
                LinkRow(
                    title: "Release notes", detail: "What changed in each version",
                    url: Self.repository.appending(path: "releases"))
                RowDivider()
                LinkRow(
                    title: "Source code", detail: "github.com/kenil-kanani/notchfleet", url: Self.repository)
                RowDivider()
                LinkRow(
                    title: "Report a problem", detail: "Open an issue on GitHub",
                    url: Self.repository.appending(path: "issues/new/choose"))
            }
            Text(
                "Free and open source under the MIT License. Updates use Sparkle. Unofficial. Not affiliated with T3 Tools, Inc."
            )
            .font(.system(size: 12))
            .foregroundStyle(T3.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension AccessLevel {
    /// What this access lets NotchFleet do, in a line.
    fileprivate var detail: String {
        switch self {
        case .readOnly: "Alerts only. You answer every question in T3 Code"
        case .partial: "Answers, messages and stops runs in threads up to the level you picked when you approved it"
        case .full: "Answers, messages and stops runs in every thread"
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
