import CryptoKit
import Foundation

/// The parts of OAuth 2.1 that MCP clients use: discovery, PKCE, the authorization request
/// and the code exchange. T3 Code issues one 30-day token per sign-in, without refresh tokens.
public enum OAuth {
    /// Where the app receives the approval. T3 Code accepts any port on a loopback
    /// redirect (RFC 8252 §7.3), so this is registered once without a port.
    public static let redirectPath = "/callback"
    public static let registeredRedirectURI = "http://127.0.0.1\(redirectPath)"

    /// The URL of T3 Code's approval page for this sign-in.
    public static func authorizationURL(
        endpoint: URL,
        clientID: String,
        redirectURI: URL,
        pkce: PKCE,
        state: String,
        resource: URL
    ) -> URL {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems =
            (components.queryItems ?? []) + [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: clientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI.absoluteString),
                URLQueryItem(name: "code_challenge", value: pkce.challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "resource", value: resource.absoluteString),
            ]
        // A "+" left as is would read as a space on the server.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    /// Reads the redirect back from the approval page and returns the authorization code.
    ///
    /// The state must match the one sent, so an approval meant for another sign-in can't be
    /// slipped in. The `iss` parameter (RFC 9207) must name the server the sign-in started with.
    public static func authorizationCode(
        from callback: URL,
        expectedState: String,
        expectedIssuer: String
    ) throws(SignInError) -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") {
            guard value("state") == expectedState else { throw .unexpectedResponse }
            throw error == "access_denied" ? .denied : .server(value("error_description") ?? error)
        }
        guard value("state") == expectedState, value("iss") == expectedIssuer else {
            throw .unexpectedResponse
        }
        guard let code = value("code"), !code.isEmpty else { throw .unexpectedResponse }
        return code
    }

    /// Encodes form fields for a token or revocation request.
    public static func formBody(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields.map { name, value in
            let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return "\(name)=\(encoded)"
        }
        return Data(body.joined(separator: "&").utf8)
    }

    /// Makes a random value for `state` and the PKCE verifier.
    public static func randomToken(bytes count: Int = 32) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64URLEncoded
    }
}

/// Proof Key for Code Exchange with S256 (RFC 7636). The verifier never leaves the app
/// until the code exchange, so a stolen authorization code is useless on its own.
public struct PKCE: Hashable, Sendable {
    public let verifier: String

    public init(verifier: String = OAuth.randomToken()) {
        self.verifier = verifier
    }

    public var challenge: String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded
    }
}

/// RFC 9728: what the MCP endpoint says about itself.
public struct ProtectedResourceMetadata: Decodable, Sendable {
    public let resource: String
    public let authorizationServers: [String]
    public let resourceName: String?
}

/// RFC 8414: where to register, approve and exchange codes.
public struct AuthorizationServerMetadata: Decodable, Sendable {
    public let issuer: String
    public let authorizationEndpoint: URL
    public let tokenEndpoint: URL
    public let registrationEndpoint: URL?
    public let revocationEndpoint: URL?
    public let codeChallengeMethodsSupported: [String]?
}

/// RFC 7591: the reply to registering the app.
public struct ClientRegistration: Decodable, Sendable {
    public let clientId: String
}

/// The reply to exchanging an authorization code.
public struct TokenResponse: Decodable, Sendable {
    public let accessToken: String
    public let tokenType: String
    public let expiresIn: Double
    public let scope: String?
}

/// An OAuth error reply, such as `{"error": "invalid_grant", "error_description": "…"}`.
struct OAuthErrorResponse: Decodable {
    let error: String
    let errorDescription: String?
}

/// Why signing in didn't work, in words people can act on.
public enum SignInError: Error, Hashable, Sendable, LocalizedError {
    /// Nothing answered at the address.
    case unreachable(String)
    /// Something answered, but it isn't T3 Code's MCP sign-in.
    case notT3Code(String)
    /// The approval page was declined.
    case denied
    /// The approval came back changed or from another sign-in.
    case unexpectedResponse
    /// T3 Code turned the request down and said why.
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .unreachable(let host):
            "Couldn't reach T3 Code at \(host). Check that it's running, then try again."
        case .notT3Code(let host):
            "\(host) answered, but it isn't a T3 Code MCP address."
        case .denied:
            "The sign-in was declined on the approval page."
        case .unexpectedResponse:
            "The approval didn't match this sign-in, so NotchFleet ignored it. Try again."
        case .server(let message):
            "T3 Code said: \(message)"
        }
    }
}

extension Data {
    /// Base64 with the URL-safe alphabet and no padding.
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension JSONDecoder {
    static let snakeCase: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
}
