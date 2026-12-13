import Foundation
import NotchFleetKit
import Observation

/// Owns the sign-in to T3 Code: loads it from the Keychain, checks it every half minute,
/// tells Peek whether NotchFleet is connected, and follows the agents while it is.
@MainActor
@Observable
final class ConnectionManager {
    private static let checkInterval: Duration = .seconds(30)

    /// The saved sign-in, if any. One machine for now; more come with linked environments.
    private(set) var credential: T3Credential?
    private(set) var lastCheck: ConnectionCheck?

    @ObservationIgnored private let model: AppModel
    /// Follows the agents on the signed-in machine.
    @ObservationIgnored let fleet: FleetMonitor
    @ObservationIgnored private var client: MCPClient?
    @ObservationIgnored private var checker: Task<Void, Never>?
    @ObservationIgnored private var isChecking = false

    /// Acts signed in without a machine, for sample cards.
    let staysConnected: Bool

    /// - Parameters:
    ///   - loadsSavedSignIn: `false` leaves the Keychain alone, for `--preview`, which shows a
    ///     fixed look and doesn't need T3 Code.
    ///   - staysConnected: Acts signed in without a machine, for `--card`, so Peek follows the
    ///     sample requests the way it follows real ones.
    init(model: AppModel, loadsSavedSignIn: Bool = true, staysConnected: Bool = false) {
        self.model = model
        self.staysConnected = staysConnected
        fleet = FleetMonitor(model: model)
        credential = loadsSavedSignIn ? CredentialStore.loadAll().first : nil
        publish()
        fleet.onTrouble = { [weak self] in
            Task { await self?.check() }
        }
        checker = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: Self.checkInterval)
            }
        }
    }

    var status: FleetState.Connection { model.fleet.connection }

    /// Saves a new sign-in, after reading the machine's name and version.
    func connect(_ new: T3Credential) async throws {
        var credential = new
        let client = MCPClient(endpoint: credential.address.mcpURL, token: credential.accessToken)
        credential.machine = try? await client.callTool("t3_environment_read", as: MachineInfo.self)
        try CredentialStore.save(credential)
        let old = self.credential
        self.credential = credential
        self.client = client
        lastCheck = .ok
        publish()

        // End the sign-in this one replaces.
        if let old, old.accessToken != credential.accessToken {
            if old.address != credential.address { CredentialStore.delete(old) }
            await T3SignIn().revoke(old)
        }
    }

    /// Forgets the sign-in here and ends it on the machine.
    func signOut() async {
        guard let credential else { return }
        self.credential = nil
        client = nil
        lastCheck = nil
        CredentialStore.delete(credential)
        publish()
        await T3SignIn().revoke(credential)
    }

    /// Checks that the machine answers and still accepts the sign-in.
    func check() async {
        guard var credential else { return publish() }
        // The event streams may all report trouble at once. One check answers them all.
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let client = self.client ?? MCPClient(endpoint: credential.address.mcpURL, token: credential.accessToken)
        self.client = client
        do {
            if credential.machine == nil {
                credential.machine = try await client.callTool("t3_environment_read", as: MachineInfo.self)
                if self.credential?.address == credential.address {
                    self.credential = credential
                    try? CredentialStore.save(credential)
                }
            } else {
                try await client.ping()
            }
            lastCheck = .ok
        } catch .unauthorized {
            lastCheck = .unauthorized
        } catch .unreachable {
            lastCheck = .unreachable
            // Start a fresh session when T3 Code comes back.
            self.client = nil
        } catch {
            // The machine answered, so it's reachable; the reply just wasn't what we asked for.
            lastCheck = .ok
        }
        publish()
    }

    private func publish() {
        let connection: FleetState.Connection =
            staysConnected ? .connected : .resolve(credential: credential, lastCheck: lastCheck, now: .now)
        model.fleet.connection = connection
        // Follow the agents while signed in. While T3 Code is away, the streams keep retrying.
        if let credential, connection != .signedOut {
            fleet.start(credential)
        } else {
            fleet.stop()
        }
    }
}
