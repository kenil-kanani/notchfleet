import Foundation
import Testing

@testable import NotchFleetKit

/// Runs against a real T3 Code when `T3CODE_MCP_URL` is set, for example:
///
///     T3CODE_MCP_URL=http://127.0.0.1:3773/mcp make test
///
/// Only the public sign-in steps run: reading the sign-in details and registering
/// NotchFleet. Nothing is approved and no token is issued.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["T3CODE_MCP_URL"] != nil))
struct LiveT3CodeTests {
    private var address: ServerAddress {
        get throws { try ServerAddress(parsing: ProcessInfo.processInfo.environment["T3CODE_MCP_URL"] ?? "") }
    }

    @Test func findsTheSignInAndRegisters() async throws {
        let signIn = T3SignIn()
        let server = try await signIn.discover(try address)
        #expect(server.name == "T3 Code")

        let pending = try await signIn.begin(server, redirectURI: URL(string: "http://127.0.0.1:49999/callback")!)
        #expect(!pending.clientID.isEmpty)
        #expect(pending.approvalPage.absoluteString.hasPrefix(server.authorizationEndpoint.absoluteString))
    }

    @Test func refusesCallsWithoutASignIn() async throws {
        let client = MCPClient(endpoint: try address.mcpURL, token: "not-a-real-token")
        await #expect(throws: MCPError.unauthorized) { try await client.ping() }
    }
}
