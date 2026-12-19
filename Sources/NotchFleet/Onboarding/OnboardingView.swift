import AppKit
import NotchFleetKit
import SwiftUI

/// The window that connects NotchFleet to T3 Code, styled like T3 Code's own dialogs.
struct OnboardingView: View {
    static let size = CGSize(width: 560, height: 530)

    let model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // Room for the window buttons, which sit over the content.
            Color.clear.frame(height: 40)

            ZStack(alignment: .top) {
                page
                    .id(model.step)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            footer
                .padding(.horizontal, 20)
                .frame(height: 60)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(T3.surface)
        .foregroundStyle(T3.text)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .animation(stepAnimation, value: model.step)
        .animation(.easeOut(duration: 0.2), value: model.approval)
        .animation(.easeOut(duration: 0.2), value: model.search)
    }

    // MARK: Pages

    private var page: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            switch model.step {
            case .welcome: WelcomePage()
            case .find: FindPage(model: model)
            case .access: AccessPage(model: model)
            case .approve: ApprovePage(model: model)
            case .done: DonePage(model: model)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label = model.stepLabel {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T3.secondary)
            }
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .tracking(-0.2)
                .accessibilityAddTraits(.isHeader)
            Text(description)
                .font(.system(size: 13.5))
                .foregroundStyle(T3.muted)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var title: String {
        switch model.step {
        case .welcome: "Welcome to NotchFleet"
        case .find: model.search == .notFound ? "Find T3 Code" : "Connect this Mac"
        case .access: "Choose what NotchFleet may do"
        case .approve: "Approve NotchFleet in your browser"
        case .done: "\(model.credential?.machineName ?? "This Mac") is connected"
        }
    }

    private var description: String {
        switch model.step {
        case .welcome:
            "Meet Peek, who lives in your notch. Answer your T3 Code agents from there, so they never sit waiting on you."
        case .find:
            switch model.search {
            case .searching: "Looking for T3 Code on this Mac…"
            case .found: "NotchFleet found T3 Code running here."
            case .notFound: "T3 Code isn't running on this Mac. Open it, or connect another machine by its address."
            }
        case .access:
            "You'll confirm this on T3 Code's own approval page."
        case .approve:
            "A page from T3 Code opened. Choose \(model.accessChoice.title), then approve."
        case .done:
            "Peek now keeps an eye on your agents and lets you know when they need you."
        }
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        HStack(spacing: 8) {
            if model.step == .welcome {
                Text("Unofficial. Not affiliated with T3 Tools, Inc.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(T3.dim)
            } else if model.canGoBack {
                Button("Back", action: model.back)
                    .buttonStyle(T3ButtonStyle(kind: .ghost))
                    .keyboardShortcut(.cancelAction)
            }
            Spacer()
            footerActions
        }
    }

    @ViewBuilder private var footerActions: some View {
        switch model.step {
        case .welcome:
            Button("Get started", action: model.getStarted)
                .buttonStyle(T3ButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
        case .find:
            Button {
                Task { await model.continueFromFind() }
            } label: {
                HStack(spacing: 6) {
                    if model.isCheckingAddress {
                        ProgressView().controlSize(.small).tint(.white)
                    }
                    Text(model.isCheckingAddress ? "Checking…" : "Continue")
                }
            }
            .buttonStyle(T3ButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canContinueFromFind)
        case .access:
            Button(action: model.startApproval) {
                HStack(spacing: 6) {
                    Text("Continue in browser")
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(T3ButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        case .approve:
            if case .failed = model.approval {
                Button("Try again", action: model.retry)
                    .buttonStyle(T3ButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Open the page again", action: model.openPageAgain)
                    .buttonStyle(T3ButtonStyle(kind: .outline))
                    .disabled(model.approval != .waiting)
            }
        case .done:
            Button("Finish", action: model.finish)
                .buttonStyle(T3ButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Motion

    private var stepAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.42, dampingFraction: 0.88)
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let distance: CGFloat = model.isMovingForward ? 24 : -24
        return .asymmetric(
            insertion: .offset(x: distance).combined(with: .opacity),
            removal: .offset(x: -distance).combined(with: .opacity)
        )
    }
}

// MARK: - Welcome

private struct WelcomePage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                T3Feature(
                    symbol: "text.bubble",
                    color: T3.indigo,
                    title: "Answer questions in the notch",
                    detail: "Options, custom answers and several questions at once."
                )
                T3Feature(
                    symbol: "checkmark.shield",
                    color: T3.amber,
                    title: "Reach approvals in one click",
                    detail: "Opens the exact thread in T3 Code."
                )
                T3Feature(
                    symbol: "checkmark.circle",
                    color: T3.green,
                    title: "Know when runs finish or fail",
                    detail: "Small cards that leave on their own."
                )
            }
        }
    }
}

// MARK: - Find T3 Code

private struct FindPage: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: model.useThisMac) {
                T3MachineRow(
                    symbol: "laptopcomputer",
                    name: "This Mac",
                    detail: "T3 Code · \(ServerAddress.thisMac.displayName)",
                    isSelected: model.usesThisMac && model.search == .found
                ) {
                    thisMacStatus
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.search != .found)

            VStack(alignment: .leading, spacing: 6) {
                T3Hint(text: "Or connect another machine by its address")
                T3TextField(
                    placeholder: "https://big-box.tail1234.ts.net",
                    text: $model.otherAddress,
                    isInvalid: model.addressError != nil
                ) {
                    guard model.canContinueFromFind else { return }
                    Task { await model.continueFromFind() }
                }
                .onChange(of: model.otherAddress) { _, address in
                    if !address.isEmpty { model.editOtherAddress() }
                }
                if let error = model.addressError {
                    T3Hint(text: error, color: T3.red)
                        .transition(.opacity)
                }
            }

            if model.search == .notFound {
                T3Hint(text: "Not finding it? Open T3 Code first, then try again.")
            }
        }
    }

    @ViewBuilder private var thisMacStatus: some View {
        switch model.search {
        case .searching:
            ProgressView().controlSize(.small)
        case .found:
            T3Badge(text: "Running", color: T3.green)
        case .notFound:
            Button("Try again") {
                Task { await model.findThisMac() }
            }
            .buttonStyle(T3ButtonStyle(kind: .outline))
            .controlSize(.small)
        }
    }
}

// MARK: - Access

private struct AccessPage: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 8) {
                ForEach(OnboardingModel.AccessChoice.allCases, id: \.self) { choice in
                    T3RadioCard(
                        title: choice.title,
                        detail: choice.detail,
                        isSelected: model.accessChoice == choice
                    ) {
                        if choice == .full {
                            T3Badge(text: "Recommended", color: T3.primary)
                        }
                    } action: {
                        model.accessChoice = choice
                    }
                }
            }
            .animation(.easeOut(duration: 0.12), value: model.accessChoice)

            T3Note(
                text:
                    "NotchFleet reads your threads and acts only when you do: it sends your answers and messages, and stops a run when you click Stop. It never starts new threads, and it can't approve anything. The sign-in lasts 30 days and is kept in Keychain.",
                symbol: "lock"
            )
        }
    }
}

// MARK: - Approve

private struct ApprovePage: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            status
            ApprovalPagePicture(
                host: model.server?.address.displayName ?? ServerAddress.thisMac.displayName,
                access: model.accessChoice.title
            )
            T3Hint(
                text:
                    "No browser signed in to T3 Code? Create a pairing code in T3 Code → Settings → Sharing & access, then enter it as the sign-in code on that page."
            )
        }
    }

    @ViewBuilder private var status: some View {
        switch model.approval {
        case .opening:
            Waiting(text: "Opening T3 Code's approval page…")
        case .waiting:
            Waiting(text: "Waiting for your approval…")
        case .finishing:
            Waiting(text: "Finishing sign-in…")
        case .failed(let message):
            T3Note(text: message, color: T3.red, symbol: "exclamationmark.triangle")
        }
    }

    private struct Waiting: View {
        let text: String

        var body: some View {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(text).font(.system(size: 13.5)).foregroundStyle(T3.muted)
            }
            .frame(height: 20)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A small picture of T3 Code's approval page, so people know what to look for.
private struct ApprovalPagePicture: View {
    let host: String
    let access: String

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 9))
                Text("\(host)/connect-agent")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(T3.secondary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .background(Color.white.opacity(0.04))

            VStack(alignment: .leading, spacing: 8) {
                Text("Connect NotchFleet").font(.system(size: 14, weight: .semibold))
                Text("What it may do").font(.system(size: 12.5)).foregroundStyle(T3.muted)
                HStack {
                    Text(access).font(.system(size: 13))
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(T3.secondary)
                }
                .padding(.horizontal, 10)
                .frame(width: 200, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x0A0A0A)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(T3.input))
                HStack {
                    Spacer()
                    Text("Approve \(access)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8).fill(T3.primary))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(T3.border))
        .accessibilityHidden(true)
    }
}

// MARK: - Done

private struct DonePage: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let credential = model.credential {
                T3MachineRow(
                    symbol: credential.address.isLoopback ? "laptopcomputer" : "server.rack",
                    name: credential.machineName,
                    detail:
                        "\(credential.access.title) · sign-in ends \(credential.expiresAt.formatted(.dateTime.day().month(.abbreviated)))"
                ) {
                    T3Badge(text: "Connected", color: T3.green)
                }
            }
            if let note = model.accessNote {
                T3Note(text: note, color: T3.amber, symbol: "exclamationmark.triangle")
            }
            T3Note(
                text:
                    "T3 Code can notify you too. To avoid double alerts, keep its notifications off in T3 Code → Settings → General → Notifications."
            )
        }
    }
}
