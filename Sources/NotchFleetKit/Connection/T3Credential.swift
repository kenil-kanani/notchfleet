import Foundation

/// What NotchFleet may do on a machine, read from the scopes T3 Code granted.
///
/// T3 Code has five levels. Supervised, Auto-accept edits and Auto grant the same scopes,
/// so they read as `.partial` here.
public enum AccessLevel: String, Codable, Hashable, Sendable {
    /// Alerts only. Every answer happens in T3 Code.
    case readOnly
    /// Answers threads up to the level picked on the approval page.
    case partial
    /// Answers every thread.
    case full

    public init(scopes: some Collection<String>) {
        if !scopes.contains("orchestration:operate") {
            self = .readOnly
        } else if scopes.contains("settings:write") {
            self = .full
        } else {
            self = .partial
        }
    }

    public var title: String {
        switch self {
        case .readOnly: "Read only"
        case .partial: "Partial access"
        case .full: "Full access"
        }
    }
}

/// A sign-in to one machine's T3 Code. Saved in the Keychain, never in plain files.
public struct T3Credential: Codable, Hashable, Sendable {
    /// How long before the end of a sign-in Peek starts looking tired.
    public static let endingSoonInterval: TimeInterval = 3 * 24 * 60 * 60

    public var address: ServerAddress
    public var issuer: String
    public var clientID: String
    public var revocationEndpoint: URL?
    public var accessToken: String
    public var expiresAt: Date
    public var access: AccessLevel
    /// Filled in once NotchFleet has read the machine's details.
    public var machine: MachineInfo?

    public init(
        address: ServerAddress,
        issuer: String,
        clientID: String,
        revocationEndpoint: URL?,
        accessToken: String,
        expiresAt: Date,
        access: AccessLevel,
        machine: MachineInfo? = nil
    ) {
        self.address = address
        self.issuer = issuer
        self.clientID = clientID
        self.revocationEndpoint = revocationEndpoint
        self.accessToken = accessToken
        self.expiresAt = expiresAt
        self.access = access
        self.machine = machine
    }

    public func isExpired(at now: Date) -> Bool { now >= expiresAt }

    public func endsSoon(at now: Date) -> Bool {
        !isExpired(at: now) && expiresAt.timeIntervalSince(now) <= Self.endingSoonInterval
    }

    /// The name to show for the machine.
    public var machineName: String {
        if address.isLoopback { return "This Mac" }
        return machine?.label ?? address.displayName
    }
}

extension T3Credential: CustomStringConvertible, CustomDebugStringConvertible {
    /// Leaves the token out, so it never ends up in a log.
    public var description: String {
        "T3Credential(\(address.displayName), \(access.title), expires \(expiresAt))"
    }

    public var debugDescription: String { description }
}

/// What a machine says about itself through `t3_environment_read`.
public struct MachineInfo: Codable, Hashable, Sendable {
    public var environmentId: String
    public var label: String
    public var serverVersion: String

    public init(environmentId: String, label: String, serverVersion: String) {
        self.environmentId = environmentId
        self.label = label
        self.serverVersion = serverVersion
    }
}

/// The result of the last check against a machine.
public enum ConnectionCheck: Hashable, Sendable {
    case ok
    /// The sign-in was revoked or has run out.
    case unauthorized
    /// Nothing answered.
    case unreachable
}

extension FleetState.Connection {
    /// Works out the connection status Peek shows.
    public static func resolve(
        credential: T3Credential?,
        lastCheck: ConnectionCheck?,
        now: Date
    ) -> FleetState.Connection {
        guard let credential, !credential.isExpired(at: now) else { return .signedOut }
        switch lastCheck {
        case .unauthorized:
            return .signedOut
        case .unreachable:
            return credential.address.isLoopback ? .t3CodeNotRunning : .offline
        case .ok, nil:
            return credential.endsSoon(at: now) ? .signInEnding : .connected
        }
    }
}
