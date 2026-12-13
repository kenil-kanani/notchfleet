import Foundation

/// Signs NotchFleet in to a machine's T3 Code, the way any MCP client does:
///
/// 1. `discover` reads the MCP endpoint's public sign-in details.
/// 2. `begin` registers NotchFleet and builds the link to T3 Code's approval page.
/// 3. You approve in the browser, which comes back to `LoopbackServer`.
/// 4. `finish` checks the reply and trades the code for a 30-day token.
public struct T3SignIn: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport.shared) {
        self.transport = transport
    }

    /// A machine's sign-in details.
    public struct Server: Sendable {
        public let address: ServerAddress
        public let issuer: String
        public let authorizationEndpoint: URL
        public let tokenEndpoint: URL
        public let registrationEndpoint: URL
        public let revocationEndpoint: URL?
        /// What the server calls itself, normally "T3 Code".
        public let name: String?
    }

    /// A sign-in waiting for you to approve it.
    public struct Pending: Sendable {
        public let server: Server
        public let clientID: String
        public let pkce: PKCE
        public let state: String
        public let redirectURI: URL
        /// T3 Code's approval page for this sign-in.
        public let approvalPage: URL
    }

    // MARK: Steps

    public func discover(_ address: ServerAddress) async throws(SignInError) -> Server {
        let host = address.displayName
        let resourceURL = address.origin.appending(path: ".well-known/oauth-protected-resource/mcp")
        let resource: ProtectedResourceMetadata = try await getJSON(resourceURL, host: host)

        guard Self.sameResource(resource.resource, address.mcpURL),
            let issuer = resource.authorizationServers.first,
            let issuerURL = URL(string: issuer)
        else { throw .notT3Code(host) }

        let metadataURL = issuerURL.appending(path: ".well-known/oauth-authorization-server")
        let metadata: AuthorizationServerMetadata = try await getJSON(metadataURL, host: host)
        guard metadata.issuer == issuer,
            metadata.codeChallengeMethodsSupported?.contains("S256") == true,
            let registrationEndpoint = metadata.registrationEndpoint
        else { throw .notT3Code(host) }

        return Server(
            address: address,
            issuer: issuer,
            authorizationEndpoint: metadata.authorizationEndpoint,
            tokenEndpoint: metadata.tokenEndpoint,
            registrationEndpoint: registrationEndpoint,
            revocationEndpoint: metadata.revocationEndpoint,
            name: resource.resourceName
        )
    }

    public func begin(_ server: Server, redirectURI: URL) async throws(SignInError) -> Pending {
        let registration: JSONValue = .object([
            "client_name": .string("NotchFleet"),
            "redirect_uris": .array([.string(OAuth.registeredRedirectURI)]),
            "token_endpoint_auth_method": .string("none"),
        ])
        var request = URLRequest(url: server.registrationEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONEncoder().encode(registration)
        let client: ClientRegistration = try await sendJSON(request, host: server.address.displayName)

        let pkce = PKCE()
        let state = OAuth.randomToken()
        let page = OAuth.authorizationURL(
            endpoint: server.authorizationEndpoint,
            clientID: client.clientId,
            redirectURI: redirectURI,
            pkce: pkce,
            state: state,
            resource: server.address.mcpURL
        )
        return Pending(
            server: server,
            clientID: client.clientId,
            pkce: pkce,
            state: state,
            redirectURI: redirectURI,
            approvalPage: page
        )
    }

    public func finish(_ pending: Pending, callback: URL, now: Date = Date()) async throws(SignInError)
        -> T3Credential
    {
        let code = try OAuth.authorizationCode(
            from: callback,
            expectedState: pending.state,
            expectedIssuer: pending.server.issuer
        )
        var request = URLRequest(url: pending.server.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = OAuth.formBody([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", pending.redirectURI.absoluteString),
            ("client_id", pending.clientID),
            ("code_verifier", pending.pkce.verifier),
            ("resource", pending.server.address.mcpURL.absoluteString),
        ])
        let token: TokenResponse = try await sendJSON(request, host: pending.server.address.displayName)
        guard token.tokenType.lowercased() == "bearer", !token.accessToken.isEmpty else {
            throw .unexpectedResponse
        }

        return T3Credential(
            address: pending.server.address,
            issuer: pending.server.issuer,
            clientID: pending.clientID,
            revocationEndpoint: pending.server.revocationEndpoint,
            accessToken: token.accessToken,
            expiresAt: now.addingTimeInterval(token.expiresIn),
            access: AccessLevel(scopes: (token.scope ?? "").split(separator: " ").map(String.init))
        )
    }

    /// Ends a sign-in on the server (RFC 7009). Best effort: the token is deleted locally either way.
    public func revoke(_ credential: T3Credential) async {
        guard let endpoint = credential.revocationEndpoint else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = OAuth.formBody([("token", credential.accessToken), ("token_type_hint", "access_token")])
        _ = try? await transport.send(request)
    }

    // MARK: HTTP

    private func getJSON<Body: Decodable>(_ url: URL, host: String) async throws(SignInError) -> Body {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await sendJSON(request, host: host, notFound: .notT3Code(host))
    }

    private func sendJSON<Body: Decodable>(
        _ request: URLRequest,
        host: String,
        notFound: SignInError? = nil
    ) async throws(SignInError) -> Body {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError where error.meansUnreachable {
            throw .unreachable(host)
        } catch {
            throw .server(error.localizedDescription)
        }

        guard (200..<300).contains(response.statusCode) else {
            if let notFound, response.statusCode == 404 { throw notFound }
            if let reply = try? JSONDecoder.snakeCase.decode(OAuthErrorResponse.self, from: data) {
                throw .server(reply.errorDescription ?? reply.error)
            }
            throw notFound ?? .server("HTTP \(response.statusCode)")
        }
        do {
            return try JSONDecoder.snakeCase.decode(Body.self, from: data)
        } catch {
            throw notFound ?? .unexpectedResponse
        }
    }

    /// Whether the resource the server names is the MCP URL we asked about.
    static func sameResource(_ named: String, _ expected: URL) -> Bool {
        guard let url = URL(string: named) else { return false }
        func key(_ url: URL) -> String {
            let path = url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
            return "\(url.scheme?.lowercased() ?? "")://\(url.host()?.lowercased() ?? ""):\(url.port ?? -1)\(path)"
        }
        return key(url) == key(expected)
    }
}
