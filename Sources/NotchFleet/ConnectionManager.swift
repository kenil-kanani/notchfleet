import Foundation
import NotchFleetKit
import Observation

/// Owns the sign-in to T3 Code: loads it from the Keychain, checks it every half minute,
/// and tells Peek whether NotchFleet is connected.
@MainActor
@Observable
final class ConnectionManager {
    private static let checkInterval: Duration = .seconds(30)

    /// The saved sign-in, if any. One machine for now; more come with linked environments.
    private(set) var credential: T3Credential?
    private(set) var lastCheck: ConnectionCheck?

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var client: MCPClient?
    @ObservationIgnored private var monitor: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        credential = CredentialStore.loadAll().first
        publish()
        monitor = Task { [weak self] in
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
        model.fleet.connection = .resolve(credential: credential, lastCheck: lastCheck, now: .now)
    }
}
