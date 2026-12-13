import Foundation

/// The MCP address of a machine running T3 Code, such as `http://127.0.0.1:3773/mcp`.
public struct ServerAddress: Hashable, Sendable, Codable {
    /// T3 Code's default port on this Mac.
    public static let defaultPort = 3773
    /// T3 Code on this Mac, at its default port.
    public static let thisMac = ServerAddress(
        validatedURL: URL(string: "http://127.0.0.1:\(defaultPort)/mcp")!
    )

    /// The MCP endpoint.
    public let mcpURL: URL

    private init(validatedURL: URL) {
        mcpURL = validatedURL
    }

    /// Reads an address the way people paste it: `localhost:3773`, `https://box.example.ts.net`,
    /// or the full MCP URL from T3 Code → Settings → Sharing & access.
    public init(parsing input: String) throws(AddressError) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }

        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            let host = trimmed.split(separator: "/", maxSplits: 1).first.map(String.init) ?? trimmed
            withScheme = (Self.isLoopback(host: Self.hostName(fromAuthority: host)) ? "http://" : "https://") + trimmed
        }

        guard var components = URLComponents(string: withScheme),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = components.host?.lowercased(), !host.isEmpty,
            components.user == nil, components.password == nil,
            components.query == nil, components.fragment == nil
        else { throw .invalid }

        guard scheme == "https" || Self.isLoopback(host: host) else { throw .insecure }

        switch components.path {
        case "", "/", "/mcp", "/mcp/": break
        default: throw .invalid
        }

        components.scheme = scheme
        components.host = host
        components.path = "/mcp"
        guard let url = components.url else { throw .invalid }
        mcpURL = url
    }

    /// Whether the address is on this Mac.
    public var isLoopback: Bool { Self.isLoopback(host: mcpURL.host() ?? "") }

    /// The address without the scheme and path, like `localhost:3773` or `box.example.ts.net`.
    public var displayName: String {
        let host = isLoopback ? "localhost" : (mcpURL.host() ?? "")
        return mcpURL.port.map { "\(host):\($0)" } ?? host
    }

    /// The scheme, host and port, where T3 Code publishes its sign-in details.
    public var origin: URL {
        var components = URLComponents(url: mcpURL, resolvingAgainstBaseURL: false)!
        components.path = ""
        return components.url!
    }

    static func isLoopback(host: String) -> Bool {
        ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host.lowercased())
    }

    private static func hostName(fromAuthority authority: String) -> String {
        if authority.hasPrefix("[") {
            return authority.split(separator: "]").first.map { $0 + "]" } ?? authority
        }
        return authority.split(separator: ":").first.map(String.init) ?? authority
    }
}

/// Why an address can't be used.
public enum AddressError: Error, Hashable, Sendable, LocalizedError {
    case empty
    case invalid
    case insecure

    public var errorDescription: String? {
        switch self {
        case .empty:
            "Enter the address of the machine running T3 Code."
        case .invalid:
            "That isn't a T3 Code address. Copy the MCP URL from T3 Code → Settings → Sharing & access."
        case .insecure:
            "Signing in needs an https:// address. Plain http:// only works for this Mac."
        }
    }
}
