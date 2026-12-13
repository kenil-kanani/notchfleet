import Foundation
import Testing
import os

@testable import NotchFleetKit

/// Answers requests like T3 Code's sign-in endpoints, and remembers what was sent.
final class FakeT3Code: HTTPTransport {
    struct Sent: Sendable {
        let method: String
        let url: URL
        let body: String
        let headers: [String: String]
    }

    private let sent = OSAllocatedUnfairLock<[Sent]>(initialState: [])
    private let routes: @Sendable (URLRequest) throws -> (Int, String, [String: String])

    init(routes: @escaping @Sendable (URLRequest) throws -> (Int, String, [String: String])) {
        self.routes = routes
    }

    var requests: [Sent] { sent.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        sent.withLock {
            $0.append(
                Sent(
                    method: request.httpMethod ?? "GET",
                    url: request.url!,
                    body: request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? "",
                    headers: request.allHTTPHeaderFields ?? [:]
                )
            )
        }
        let (status, body, headers) = try routes(request)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (Data(body.utf8), response)
    }

    /// A server that behaves like T3 Code on this Mac.
    static func healthy(tokenScope: String = "orchestration:read orchestration:operate settings:write") -> FakeT3Code {
        FakeT3Code { request in
            switch (request.httpMethod ?? "GET", request.url!.path) {
            case ("GET", "/.well-known/oauth-protected-resource/mcp"):
                return (
                    200,
                    #"{"resource":"http://127.0.0.1:3773/mcp","authorization_servers":["http://127.0.0.1:3773"],"resource_name":"T3 Code"}"#,
                    [:]
                )
            case ("GET", "/.well-known/oauth-authorization-server"):
                return (
                    200,
                    #"""
                    {"issuer":"http://127.0.0.1:3773","authorization_endpoint":"http://127.0.0.1:3773/oauth/mcp/authorize",
                    "token_endpoint":"http://127.0.0.1:3773/oauth/mcp/token","registration_endpoint":"http://127.0.0.1:3773/oauth/mcp/register",
                    "revocation_endpoint":"http://127.0.0.1:3773/oauth/mcp/revoke","code_challenge_methods_supported":["S256"]}
                    """#,
                    [:]
                )
            case ("POST", "/oauth/mcp/register"):
                return (
                    201,
                    #"{"client_id":"signed.client","client_name":"NotchFleet","redirect_uris":["http://127.0.0.1/callback"]}"#,
                    [:]
                )
            case ("POST", "/oauth/mcp/token"):
                return (
                    200,
                    #"{"access_token":"secret-token","token_type":"Bearer","expires_in":2592000,"scope":"\#(tokenScope)"}"#,
                    [:]
                )
            case ("POST", "/oauth/mcp/revoke"):
                return (200, "{}", [:])
            default:
                return (404, "", [:])
            }
        }
    }
}

struct T3SignInTests {
    private let redirect = URL(string: "http://127.0.0.1:50123/callback")!

    @Test func signsInEndToEnd() async throws {
        let server = FakeT3Code.healthy()
        let signIn = T3SignIn(transport: server)

        let found = try await signIn.discover(.thisMac)
        #expect(found.issuer == "http://127.0.0.1:3773")
        #expect(found.name == "T3 Code")

        let pending = try await signIn.begin(found, redirectURI: redirect)
        #expect(pending.clientID == "signed.client")
        #expect(pending.approvalPage.absoluteString.hasPrefix("http://127.0.0.1:3773/oauth/mcp/authorize?"))

        let registration = try #require(server.requests.first { $0.url.path == "/oauth/mcp/register" })
        #expect(registration.body.contains(#""client_name":"NotchFleet""#))
        #expect(registration.body.contains(#"http:\/\/127.0.0.1\/callback"#))

        let now = Date(timeIntervalSince1970: 1_000_000)
        let callback = URL(
            string: "\(redirect.absoluteString)?code=c0de&state=\(pending.state)&iss=http%3A%2F%2F127.0.0.1%3A3773"
        )!
        let credential = try await signIn.finish(pending, callback: callback, now: now)
        #expect(credential.accessToken == "secret-token")
        #expect(credential.access == .full)
        #expect(credential.expiresAt == now.addingTimeInterval(2_592_000))
        #expect(credential.clientID == "signed.client")

        let exchange = try #require(server.requests.first { $0.url.path == "/oauth/mcp/token" })
        #expect(exchange.headers["Content-Type"] == "application/x-www-form-urlencoded")
        #expect(exchange.body.contains("grant_type=authorization_code"))
        #expect(exchange.body.contains("code=c0de"))
        #expect(exchange.body.contains("code_verifier=\(pending.pkce.verifier)"))
        #expect(exchange.body.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A50123%2Fcallback"))
    }

    @Test func refusesAServerThatIsntT3Code() async {
        let notT3 = FakeT3Code { _ in (404, "<html>Not here</html>", [:]) }
        await #expect(throws: SignInError.notT3Code("localhost:3773")) {
            try await T3SignIn(transport: notT3).discover(.thisMac)
        }
    }

    @Test func refusesMetadataForAnotherAddress() async {
        let other = FakeT3Code { _ in
            (200, #"{"resource":"https://evil.example/mcp","authorization_servers":["https://evil.example"]}"#, [:])
        }
        await #expect(throws: SignInError.notT3Code("localhost:3773")) {
            try await T3SignIn(transport: other).discover(.thisMac)
        }
    }

    @Test func saysWhenNothingIsListening() async {
        let closed = FakeT3Code { _ in throw URLError(.cannotConnectToHost) }
        await #expect(throws: SignInError.unreachable("localhost:3773")) {
            try await T3SignIn(transport: closed).discover(.thisMac)
        }
    }

    @Test func passesOnTokenErrors() async throws {
        let server = FakeT3Code { request in
            if request.url!.path == "/oauth/mcp/token" {
                return (
                    400,
                    #"{"error":"invalid_grant","error_description":"The authorization code is invalid or expired."}"#,
                    [:]
                )
            }
            return try FakeT3Code.healthy().routesForTests(request)
        }
        let signIn = T3SignIn(transport: server)
        let pending = try await signIn.begin(try await signIn.discover(.thisMac), redirectURI: redirect)
        let callback = URL(
            string: "\(redirect.absoluteString)?code=old&state=\(pending.state)&iss=http%3A%2F%2F127.0.0.1%3A3773")!
        await #expect(throws: SignInError.server("The authorization code is invalid or expired.")) {
            try await signIn.finish(pending, callback: callback)
        }
    }

    @Test func revokeSendsTheToken() async throws {
        let server = FakeT3Code.healthy()
        let credential = T3Credential(
            address: .thisMac,
            issuer: "http://127.0.0.1:3773",
            clientID: "c",
            revocationEndpoint: URL(string: "http://127.0.0.1:3773/oauth/mcp/revoke"),
            accessToken: "secret-token",
            expiresAt: .distantFuture,
            access: .full
        )
        await T3SignIn(transport: server).revoke(credential)
        let revoke = try #require(server.requests.first)
        #expect(revoke.url.path == "/oauth/mcp/revoke")
        #expect(revoke.body.contains("token=secret-token"))
    }

    @Test func comparesResourcesLoosely() {
        let mcp = URL(string: "http://127.0.0.1:3773/mcp")!
        #expect(T3SignIn.sameResource("http://127.0.0.1:3773/mcp/", mcp))
        #expect(T3SignIn.sameResource("HTTP://127.0.0.1:3773/mcp", mcp))
        #expect(!T3SignIn.sameResource("http://127.0.0.1:3774/mcp", mcp))
        #expect(!T3SignIn.sameResource("http://127.0.0.1:3773/other", mcp))
    }
}

extension FakeT3Code {
    /// The healthy server's answer for a request, for fakes that change one route.
    func routesForTests(_ request: URLRequest) throws -> (Int, String, [String: String]) {
        try routes(request)
    }
}
