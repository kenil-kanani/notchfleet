import Foundation
import Testing
import os

@testable import NotchFleetKit

struct ConnectionTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func credential(expiresIn seconds: TimeInterval, address: ServerAddress = .thisMac) -> T3Credential {
        T3Credential(
            address: address,
            issuer: "http://127.0.0.1:3773",
            clientID: "c",
            revocationEndpoint: nil,
            accessToken: "secret-token",
            expiresAt: now.addingTimeInterval(seconds),
            access: .full
        )
    }

    @Test func noSignInMeansSignedOut() {
        #expect(FleetState.Connection.resolve(credential: nil, lastCheck: nil, now: now) == .signedOut)
    }

    @Test func anExpiredSignInMeansSignedOut() {
        let expired = credential(expiresIn: -1)
        #expect(FleetState.Connection.resolve(credential: expired, lastCheck: .ok, now: now) == .signedOut)
    }

    @Test func aRevokedSignInMeansSignedOut() {
        let revoked = credential(expiresIn: 86_400 * 20)
        #expect(FleetState.Connection.resolve(credential: revoked, lastCheck: .unauthorized, now: now) == .signedOut)
    }

    @Test func unreachableMeansNotRunningHereAndOfflineElsewhere() throws {
        let local = credential(expiresIn: 86_400 * 20)
        let remote = credential(
            expiresIn: 86_400 * 20,
            address: try ServerAddress(parsing: "https://box.example.ts.net")
        )
        #expect(
            FleetState.Connection.resolve(credential: local, lastCheck: .unreachable, now: now) == .t3CodeNotRunning)
        #expect(FleetState.Connection.resolve(credential: remote, lastCheck: .unreachable, now: now) == .offline)
    }

    @Test func theLastThreeDaysAreSignInEnding() {
        let ending = credential(expiresIn: 86_400 * 2)
        let fine = credential(expiresIn: 86_400 * 4)
        #expect(FleetState.Connection.resolve(credential: ending, lastCheck: .ok, now: now) == .signInEnding)
        #expect(FleetState.Connection.resolve(credential: fine, lastCheck: .ok, now: now) == .connected)
        #expect(FleetState.Connection.resolve(credential: fine, lastCheck: nil, now: now) == .connected)
    }

    @Test func credentialsNeverPrintTheirToken() {
        let saved = credential(expiresIn: 60)
        #expect(!String(describing: saved).contains("secret-token"))
        #expect(!String(reflecting: saved).contains("secret-token"))
    }

    @Test func credentialsSurviveARoundTrip() throws {
        var saved = credential(expiresIn: 60)
        saved.machine = MachineInfo(environmentId: "env-1", label: "Kenil's MacBook Pro", serverVersion: "0.1.16")
        let decoded = try JSONDecoder().decode(T3Credential.self, from: JSONEncoder().encode(saved))
        #expect(decoded == saved)
    }

    @Test func machineNamePrefersThisMac() throws {
        var local = credential(expiresIn: 60)
        local.machine = MachineInfo(environmentId: "e", label: "Studio", serverVersion: "1")
        #expect(local.machineName == "This Mac")

        var remote = credential(expiresIn: 60, address: try ServerAddress(parsing: "https://box.example.ts.net"))
        #expect(remote.machineName == "box.example.ts.net")
        remote.machine = MachineInfo(environmentId: "e", label: "Big Box", serverVersion: "1")
        #expect(remote.machineName == "Big Box")
    }
}

struct MCPClientTests {
    private let endpoint = URL(string: "http://127.0.0.1:3773/mcp")!

    @Test func readsServerSentEvents() {
        let stream = "event: message\r\ndata: {\"a\":1}\r\n\r\ndata: {\"b\":\r\ndata: 2}\n\n"
        let events = ServerSentEvents.dataFields(in: Data(stream.utf8)).map { String(decoding: $0, as: UTF8.self) }
        #expect(events == [#"{"a":1}"#, "{\"b\":\n2}"])
    }

    @Test func findsTheReplyWithTheRightID() throws {
        let stream = """
            data: {"jsonrpc":"2.0","method":"notifications/message","params":{}}

            data: {"jsonrpc":"2.0","id":7,"result":{"ok":true}}


            """
        let message = try MCPClient.message(withID: 7, in: Data(stream.utf8), contentType: "text/event-stream")
        #expect(message.result == .object(["ok": .bool(true)]))
    }

    /// A fake MCP server that hands out a session and answers a few methods.
    private func server(expireSessionOnce: Bool = false, status: Int = 200) -> FakeT3Code {
        let expired = OSAllocatedUnfairLock(initialState: !expireSessionOnce)
        return FakeT3Code { request in
            guard status == 200 else { return (status, "", [:]) }
            let body = try JSONDecoder().decode([String: JSONValue].self, from: request.httpBody ?? Data())
            guard case .string(let method) = body["method"] else { return (400, "", [:]) }
            let id = body["id"].map { value -> String in
                if case .number(let number) = value { return String(Int(number)) }
                return "null"
            }
            switch method {
            case "initialize":
                return (
                    200,
                    #"{"jsonrpc":"2.0","id":\#(id ?? "0"),"result":{"protocolVersion":"2025-06-18","serverInfo":{"name":"T3 Code","version":"0.1.16"}}}"#,
                    ["Content-Type": "application/json", "mcp-session-id": "session-1"]
                )
            case "notifications/initialized":
                return (202, "", [:])
            case "tools/call":
                let firstCall = expired.withLock { seen in
                    defer { seen = true }
                    return !seen
                }
                if firstCall { return (404, "", [:]) }
                let result =
                    #"{"jsonrpc":"2.0","id":\#(id ?? "0"),"result":{"content":[{"type":"text","text":"{\"environmentId\":\"env-1\",\"label\":\"Kenil's MacBook Pro\",\"serverVersion\":\"0.1.16\"}"}]}}"#
                return (200, "data: \(result)\n\n", ["Content-Type": "text/event-stream"])
            default:
                return (200, #"{"jsonrpc":"2.0","id":\#(id ?? "0"),"result":{}}"#, ["Content-Type": "application/json"])
            }
        }
    }

    @Test func callsAToolAndDecodesItsResult() async throws {
        let fake = server()
        let client = MCPClient(endpoint: endpoint, token: "secret-token", transport: fake)
        let machine: MachineInfo = try await client.callTool("t3_environment_read")
        #expect(machine.label == "Kenil's MacBook Pro")
        #expect(machine.serverVersion == "0.1.16")

        let call = try #require(fake.requests.last)
        #expect(call.headers["Authorization"] == "Bearer secret-token")
        #expect(call.headers["mcp-session-id"] == "session-1")
        #expect(call.headers["mcp-protocol-version"] == "2025-06-18")
    }

    @Test func startsANewSessionWhenTheServerForgetsIt() async throws {
        let fake = server(expireSessionOnce: true)
        let client = MCPClient(endpoint: endpoint, token: "t", transport: fake)
        let _: MachineInfo = try await client.callTool("t3_environment_read")
        let initializes = fake.requests.filter { $0.body.contains(#""method":"initialize""#) }
        #expect(initializes.count == 2)
    }

    @Test func aRejectedTokenMeansUnauthorized() async {
        let client = MCPClient(endpoint: endpoint, token: "old", transport: server(status: 401))
        await #expect(throws: MCPError.unauthorized) { try await client.ping() }
    }

    @Test func aClosedPortMeansUnreachable() async {
        let closed = FakeT3Code { _ in throw URLError(.cannotConnectToHost) }
        let client = MCPClient(endpoint: endpoint, token: "t", transport: closed)
        await #expect(throws: MCPError.unreachable) { try await client.ping() }
    }
}

struct LoopbackServerTests {
    @Test func receivesTheRedirectAndShowsAPage() async throws {
        let server = try await LoopbackServer.start()
        #expect(server.redirectURI.host() == "127.0.0.1")
        #expect(server.redirectURI.port != 0)

        async let callback = server.waitForCallback()
        let visit = server.redirectURI.appending(queryItems: [URLQueryItem(name: "code", value: "abc")])
        let (data, response) = try await URLSession(configuration: .ephemeral).data(from: visit)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self).contains("Approved"))

        let received = try await callback
        #expect(received.query() == "code=abc")
        server.stop()
    }

    @Test func ignoresOtherPaths() async throws {
        let server = try await LoopbackServer.start()
        let favicon = URL(string: "http://127.0.0.1:\(server.redirectURI.port!)/favicon.ico")!
        let (_, response) = try await URLSession(configuration: .ephemeral).data(from: favicon)
        #expect((response as? HTTPURLResponse)?.statusCode == 404)
        server.stop()
    }

    @Test func stoppingEndsTheWait() async throws {
        let server = try await LoopbackServer.start()
        let wait = Task { try await server.waitForCallback() }
        try await Task.sleep(for: .milliseconds(50))
        server.stop()
        await #expect(throws: CancellationError.self) { try await wait.value }
    }

    @Test func readsTheRequestLine() {
        let request = Data("GET /callback?code=1 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8)
        #expect(LoopbackServer.requestTarget(in: request) == "/callback?code=1")
        #expect(LoopbackServer.requestTarget(in: Data("GET /callback HTTP/1.1\r\n".utf8)) == nil)
        #expect(LoopbackServer.requestTarget(in: Data("POST /callback HTTP/1.1\r\n\r\n".utf8)) == nil)
    }

    @Test func pageSaysWhenTheSignInWasDeclined() {
        let declined = CallbackPage.html(for: URL(string: "http://127.0.0.1:1/callback?error=access_denied")!)
        #expect(declined.contains("wasn't connected"))
    }
}
