import AppKit
import NotchFleetKit
import Observation

/// The steps of connecting NotchFleet to T3 Code, and the work behind each one.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, Comparable {
        case welcome
        case find
        case access
        case approve
        case done

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    enum Search: Equatable {
        case searching
        case found
        case notFound
    }

    /// The level suggested before the approval page, where the real choice is made.
    enum AccessChoice: CaseIterable {
        case full
        case supervised
        case readOnly

        var title: String {
            switch self {
            case .full: "Full access"
            case .supervised: "Supervised"
            case .readOnly: "Read only"
            }
        }

        var detail: String {
            switch self {
            case .full:
                "Answer questions, send messages and stop runs on every thread. T3 Code starts new threads with Full access, and only takes these from apps at the thread's level or higher."
            case .supervised:
                "Answer questions, send messages and stop runs on Supervised threads. Full access threads open in T3 Code for these."
            case .readOnly:
                "Alerts only. Every answer happens in T3 Code."
            }
        }

        var level: AccessLevel {
            switch self {
            case .full: .full
            case .supervised: .partial
            case .readOnly: .readOnly
            }
        }
    }

    enum Approval: Equatable {
        case opening
        case waiting
        case finishing
        case failed(String)
    }

    private(set) var step: Step
    /// Which way the last step change went, so the next step slides in from that side.
    private(set) var isMovingForward = true
    let firstStep: Step

    // Find T3 Code
    private(set) var search: Search = .searching
    var usesThisMac = true
    var otherAddress = ""
    private(set) var addressError: String?
    private(set) var isCheckingAddress = false

    // Access
    var accessChoice: AccessChoice = .full

    // Approve
    private(set) var approval: Approval = .opening
    private(set) var server: T3SignIn.Server?

    // Done
    private(set) var credential: T3Credential?

    @ObservationIgnored private let connections: ConnectionManager
    @ObservationIgnored private let signIn = T3SignIn()
    @ObservationIgnored private var thisMac: T3SignIn.Server?
    @ObservationIgnored private var pending: T3SignIn.Pending?
    @ObservationIgnored private var loopback: LoopbackServer?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored var onFinish: () -> Void = {}

    init(connections: ConnectionManager, startsWithWelcome: Bool) {
        self.connections = connections
        firstStep = startsWithWelcome ? .welcome : .find
        step = firstStep
        if !startsWithWelcome { Task { await findThisMac() } }
    }

    /// The step counter shown above the title, like "Step 1 of 3".
    var stepLabel: String? {
        switch step {
        case .find: "Step 1 of 3"
        case .access: "Step 2 of 3"
        case .approve: "Step 3 of 3"
        case .welcome, .done: nil
        }
    }

    var canGoBack: Bool { step > firstStep && step != .done }

    // MARK: Navigation

    func getStarted() {
        go(to: .find)
        Task { await findThisMac() }
    }

    func back() {
        switch step {
        case .find: go(to: .welcome)
        case .access: go(to: .find)
        case .approve:
            cancelApproval()
            go(to: .access)
        case .welcome, .done: break
        }
    }

    private func go(to next: Step) {
        isMovingForward = next > step
        step = next
    }

    // MARK: Find T3 Code

    func findThisMac() async {
        search = .searching
        do {
            thisMac = try await signIn.discover(.thisMac)
            search = .found
            if otherAddress.isEmpty { usesThisMac = true }
        } catch {
            search = .notFound
            usesThisMac = false
        }
    }

    func useThisMac() {
        guard search == .found else { return }
        usesThisMac = true
        addressError = nil
    }

    func editOtherAddress() {
        usesThisMac = false
        addressError = nil
    }

    var canContinueFromFind: Bool {
        !isCheckingAddress
            && (usesThisMac ? search == .found : !otherAddress.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    func continueFromFind() async {
        addressError = nil
        if usesThisMac, let thisMac {
            server = thisMac
            return go(to: .access)
        }
        isCheckingAddress = true
        defer { isCheckingAddress = false }
        do {
            let address = try ServerAddress(parsing: otherAddress)
            server = try await signIn.discover(address)
            go(to: .access)
        } catch let error as AddressError {
            addressError = error.errorDescription
        } catch let error as SignInError {
            addressError = error.errorDescription
        } catch {
            addressError = error.localizedDescription
        }
    }

    // MARK: Approve

    func startApproval() {
        guard let server else { return go(to: .find) }
        go(to: .approve)
        approval = .opening
        signInTask?.cancel()
        signInTask = Task { await runSignIn(server) }
    }

    func openPageAgain() {
        guard let pending else { return }
        NSWorkspace.shared.open(pending.approvalPage)
    }

    func retry() {
        startApproval()
    }

    func cancelApproval() {
        signInTask?.cancel()
        signInTask = nil
        loopback?.stop()
        loopback = nil
        pending = nil
    }

    private func runSignIn(_ server: T3SignIn.Server) async {
        do {
            let loopback = try await LoopbackServer.start()
            self.loopback = loopback
            let pending = try await signIn.begin(server, redirectURI: loopback.redirectURI)
            self.pending = pending
            NSWorkspace.shared.open(pending.approvalPage)
            approval = .waiting

            let callback = try await loopback.waitForCallback()
            loopback.stop()
            approval = .finishing
            NSApp.activate()

            let credential = try await signIn.finish(pending, callback: callback)
            try await connections.connect(credential)
            self.credential = connections.credential ?? credential
            go(to: .done)
        } catch let error as SignInError {
            approval = .failed(error.errorDescription ?? "Signing in didn't work.")
        } catch {
            // Going back or closing the window cancels the sign-in. That's not a failure.
            if !Task.isCancelled, !(error is CancellationError) {
                approval = .failed("Signing in didn't work. \(error.localizedDescription)")
            }
        }
        loopback?.stop()
        loopback = nil
    }

    // MARK: Done

    /// Says so when T3 Code granted less than the level picked here.
    var accessNote: String? {
        guard let credential, credential.access != accessChoice.level else { return nil }
        switch credential.access {
        case .readOnly:
            return
                "T3 Code gave NotchFleet Read only access, so every answer happens in T3 Code. To answer from the notch, sign in again and approve a higher level."
        case .partial:
            return "T3 Code gave NotchFleet partial access. Questions on threads above that level open in T3 Code."
        case .full:
            return nil
        }
    }

    func finish() {
        onFinish()
    }
}

#if DEBUG
    extension OnboardingModel {
        /// Opens a step filled with sample content, for screenshots:
        /// `open dist/NotchFleet.app --args --onboarding approve` on a debug build.
        func showSample(_ name: String) {
            let samples: [String: Step] = [
                "welcome": .welcome, "find": .find, "access": .access, "approve": .approve, "done": .done,
            ]
            guard let sample = samples[name] else { return }
            step = sample
            approval = .waiting
            if sample == .find { Task { await findThisMac() } }
            if sample == .done {
                credential = T3Credential(
                    address: .thisMac,
                    issuer: ServerAddress.thisMac.origin.absoluteString,
                    clientID: "sample",
                    revocationEndpoint: nil,
                    accessToken: "sample",
                    expiresAt: Date.now.addingTimeInterval(30 * 24 * 60 * 60),
                    access: .full
                )
            }
        }
    }
#endif
