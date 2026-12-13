import Foundation
import Testing

@testable import NotchFleetKit

struct OAuthTests {
    @Test func pkceMatchesTheRFCExample() {
        // RFC 7636, appendix B.
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func randomTokensAreURLSafeAndLongEnoughForPKCE() {
        let token = OAuth.randomToken()
        #expect(token.count == 43)
        #expect(token.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        #expect(token != OAuth.randomToken())
    }

    @Test func approvalPageCarriesEveryParameter() throws {
        let url = OAuth.authorizationURL(
            endpoint: URL(string: "http://127.0.0.1:3773/oauth/mcp/authorize")!,
            clientID: "abc.def",
            redirectURI: URL(string: "http://127.0.0.1:50123/callback")!,
            pkce: PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            state: "state+1",
            resource: URL(string: "http://127.0.0.1:3773/mcp")!
        )
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(query["response_type"] == "code")
        #expect(query["client_id"] == "abc.def")
        #expect(query["redirect_uri"] == "http://127.0.0.1:50123/callback")
        #expect(query["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["state"] == "state+1")
        #expect(query["resource"] == "http://127.0.0.1:3773/mcp")
        #expect(url.absoluteString.contains("state%2B1"))
    }

    private let issuer = "http://127.0.0.1:3773"

    private func callback(_ query: String) -> URL {
        URL(string: "http://127.0.0.1:50123/callback?\(query)")!
    }

    @Test func acceptsTheApprovedCode() throws {
        let code = try OAuth.authorizationCode(
            from: callback("code=xyz&state=s1&iss=http%3A%2F%2F127.0.0.1%3A3773"),
            expectedState: "s1",
            expectedIssuer: issuer
        )
        #expect(code == "xyz")
    }

    @Test func rejectsAnotherSignInsState() {
        #expect(throws: SignInError.unexpectedResponse) {
            try OAuth.authorizationCode(
                from: callback("code=xyz&state=other&iss=http%3A%2F%2F127.0.0.1%3A3773"),
                expectedState: "s1",
                expectedIssuer: issuer
            )
        }
    }

    @Test func rejectsAnotherServersApproval() {
        #expect(throws: SignInError.unexpectedResponse) {
            try OAuth.authorizationCode(
                from: callback("code=xyz&state=s1&iss=https%3A%2F%2Fevil.example"),
                expectedState: "s1",
                expectedIssuer: issuer
            )
        }
        #expect(throws: SignInError.unexpectedResponse) {
            try OAuth.authorizationCode(
                from: callback("code=xyz&state=s1"), expectedState: "s1", expectedIssuer: issuer)
        }
    }

    @Test func reportsADeclinedApproval() {
        #expect(throws: SignInError.denied) {
            try OAuth.authorizationCode(
                from: callback("error=access_denied&state=s1&iss=http%3A%2F%2F127.0.0.1%3A3773"),
                expectedState: "s1",
                expectedIssuer: issuer
            )
        }
    }

    @Test func passesOnTheServersReason() {
        #expect(throws: SignInError.server("PKCE is required.")) {
            try OAuth.authorizationCode(
                from: callback("error=invalid_request&error_description=PKCE%20is%20required.&state=s1"),
                expectedState: "s1",
                expectedIssuer: issuer
            )
        }
    }

    @Test func formBodyEncodesEverythingButUnreservedCharacters() {
        let body = OAuth.formBody([("redirect_uri", "http://127.0.0.1:1/callback"), ("code", "a+b c")])
        #expect(
            String(decoding: body, as: UTF8.self) == "redirect_uri=http%3A%2F%2F127.0.0.1%3A1%2Fcallback&code=a%2Bb%20c"
        )
    }

    @Test(arguments: [
        ("orchestration:read", AccessLevel.readOnly),
        ("orchestration:read orchestration:operate", .partial),
        ("orchestration:read orchestration:operate settings:write source-control:write", .full),
    ])
    func readsTheAccessLevelFromScopes(scope: String, level: AccessLevel) {
        #expect(AccessLevel(scopes: scope.split(separator: " ").map(String.init)) == level)
    }
}
