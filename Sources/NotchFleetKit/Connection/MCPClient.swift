import Foundation

/// A small MCP client for T3 Code's Streamable HTTP endpoint: JSON-RPC requests over POST,
/// with replies as JSON or as a short server-sent event stream.
public actor MCPClient {
    public static let protocolVersion = "2025-06-18"

    private let endpoint: URL
    private let token: String
    private let transport: any HTTPTransport
    private var sessionID: String?
    private var negotiatedVersion: String?
    private var nextID = 1

    public init(endpoint: URL, token: String, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.endpoint = endpoint
        self.token = token
        self.transport = transport
    }

    /// Starts a session. Called for you by the other methods when needed.
    @discardableResult
    public func initialize() async throws(MCPError) -> InitializeResult {
        sessionID = nil
        negotiatedVersion = nil
        let result: InitializeResult = try await request(
            "initialize",
            params: .object([
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object([:]),
                "clientInfo": .object([
                    "name": .string("NotchFleet"),
                    "version": .string(Self.appVersion),
                ]),
            ])
        )
        negotiatedVersion = result.protocolVersion
        try await notify("notifications/initialized")
        return result
    }

    /// Checks that the server is there and the sign-in still works.
    public func ping() async throws(MCPError) {
        let _: JSONValue = try await sessionRequest("ping", params: .object([:]))
    }

    /// Calls a tool and decodes its structured result.
    public func callTool<Output: Decodable>(
        _ name: String,
        arguments: [String: JSONValue] = [:],
        as type: Output.Type = Output.self
    ) async throws(MCPError) -> Output {
        let result: ToolResult = try await sessionRequest(
            "tools/call",
            params: .object(["name": .string(name), "arguments": .object(arguments)])
        )
        if result.isError == true {
            throw .toolFailed(result.text ?? "The tool failed.")
        }
        let payload: Data
        if let structured = result.structuredContent {
            payload = try Self.encode(structured)
        } else if let text = result.text {
            payload = Data(text.utf8)
        } else {
            throw .invalidReply
        }
        do {
            return try JSONDecoder().decode(Output.self, from: payload)
        } catch {
            throw .invalidReply
        }
    }

    // MARK: Requests

    /// A request that needs a session. Starts one first, and starts a new one if the server
    /// has forgotten the old one.
    private func sessionRequest<Result: Decodable>(_ method: String, params: JSONValue) async throws(MCPError)
        -> Result
    {
        if negotiatedVersion == nil { try await initialize() }
        do {
            return try await request(method, params: params)
        } catch .sessionExpired {
            try await initialize()
            return try await request(method, params: params)
        }
    }

    private func request<Result: Decodable>(_ method: String, params: JSONValue) async throws(MCPError) -> Result {
        let id = nextID
        nextID += 1
        let body: JSONValue = .object([
            "jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method), "params": params,
        ])
        let (data, response) = try await post(body)
        if let session = response.value(forHTTPHeaderField: "mcp-session-id") { sessionID = session }

        let message = try Self.message(
            withID: id, in: data, contentType: response.value(forHTTPHeaderField: "content-type"))
        if let error = message.error { throw .rpc(code: error.code, message: error.message) }
        guard let result = message.result else { throw .invalidReply }
        do {
            return try JSONDecoder().decode(Result.self, from: Self.encode(result))
        } catch {
            throw .invalidReply
        }
    }

    private func notify(_ method: String) async throws(MCPError) {
        _ = try await post(.object(["jsonrpc": .string("2.0"), "method": .string(method)]))
    }

    private func post(_ body: JSONValue) async throws(MCPError) -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "mcp-session-id") }
        if let negotiatedVersion { request.setValue(negotiatedVersion, forHTTPHeaderField: "mcp-protocol-version") }
        request.httpBody = try Self.encode(body)

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError where error.meansUnreachable {
            throw .unreachable
        } catch {
            throw .transport(error.localizedDescription)
        }

        switch response.statusCode {
        case 200..<300: return (data, response)
        case 401, 403: throw .unauthorized
        case 404 where sessionID != nil: throw .sessionExpired
        default: throw .http(response.statusCode)
        }
    }

    // MARK: Parsing

    /// Finds the JSON-RPC reply with this ID in a JSON body or a server-sent event stream.
    static func message(withID id: Int, in data: Data, contentType: String?) throws(MCPError) -> RPCMessage {
        let candidates: [Data]
        if contentType?.lowercased().hasPrefix("text/event-stream") == true {
            candidates = ServerSentEvents.dataFields(in: data)
        } else {
            candidates = [data]
        }
        for candidate in candidates {
            if let message = try? JSONDecoder().decode(RPCMessage.self, from: candidate), message.id == id {
                return message
            }
        }
        throw .invalidReply
    }

    private static func encode(_ value: JSONValue) throws(MCPError) -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            throw .invalidReply
        }
    }

    static let appVersion =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
}

/// What `initialize` returns.
public struct InitializeResult: Decodable, Sendable {
    public let protocolVersion: String
    public let serverInfo: ServerInfo?

    public struct ServerInfo: Decodable, Sendable {
        public let name: String
        public let version: String?
    }
}

/// Why an MCP call didn't work.
public enum MCPError: Error, Hashable, Sendable {
    /// Nothing answered.
    case unreachable
    /// The sign-in was revoked or has run out.
    case unauthorized
    /// The server no longer knows the session.
    case sessionExpired
    case http(Int)
    case rpc(code: Int, message: String)
    case toolFailed(String)
    case invalidReply
    case transport(String)
}

/// Why T3 Code refused a tool call, read from the failure it sends back.
public struct ToolFailure: Decodable, Hashable, Sendable {
    /// A code like `runtime_mode_escalation_denied`, when T3 Code gave one.
    public let code: String?
    public let message: String

    /// T3 Code sends a refusal as JSON text with a `code` and a `message`. Anything else is
    /// taken as the message itself.
    public init(text: String) {
        if let failure = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)) {
            self = failure
        } else {
            code = nil
            message = text
        }
    }

    /// The sign-in's access is below the thread's, so T3 Code won't take this from NotchFleet.
    public var isAccessTooLow: Bool {
        code == "runtime_mode_escalation_denied" || code == "interaction_mode_escalation_denied"
            || code == "capability_denied"
    }
}

extension MCPError {
    /// The refusal, if a tool ran and refused.
    public var toolFailure: ToolFailure? {
        guard case .toolFailed(let text) = self else { return nil }
        return ToolFailure(text: text)
    }
}

struct RPCMessage: Decodable {
    let id: Int?
    let result: JSONValue?
    let error: RPCError?

    struct RPCError: Decodable {
        let code: Int
        let message: String
    }
}

struct ToolResult: Decodable {
    let content: [Content]?
    let structuredContent: JSONValue?
    let isError: Bool?

    struct Content: Decodable {
        let type: String
        let text: String?
    }

    var text: String? { content?.first { $0.type == "text" }?.text }
}

/// Reads the `data:` fields of a server-sent event stream.
enum ServerSentEvents {
    static func dataFields(in data: Data) -> [Data] {
        guard let raw = String(data: data, encoding: .utf8) else { return [] }
        // Swift treats "\r\n" as one character, so line endings are made uniform first.
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var events: [Data] = []
        var lines: [Substring] = []
        func flush() {
            if !lines.isEmpty { events.append(Data(lines.joined(separator: "\n").utf8)) }
            lines.removeAll()
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("data:") {
                let value = line.dropFirst(5)
                lines.append(value.hasPrefix(" ") ? value.dropFirst() : value)
            }
        }
        flush()
        return events
    }
}
