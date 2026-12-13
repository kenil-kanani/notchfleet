import Foundation

/// Sends a request and hands back its body line by line as it arrives, for streams that
/// stay open. A protocol so tests can feed lines without a server.
public protocol HTTPStreamingTransport: Sendable {
    /// The response, and its body as lines without their line endings. Empty lines are kept,
    /// because they end server-sent events.
    func lines(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<String, any Error>)
}

/// One push stream of T3 Code events, using the MCP Events extension (SEP-3415).
///
/// Events need MCP revision 2026-07-28, which has no sessions: every request names the
/// revision in its headers and its `_meta`, and the stream stays open with server-sent
/// events until it's cancelled.
public struct MCPEventStream: Sendable {
    public static let protocolVersion = "2026-07-28"

    private let endpoint: URL
    private let token: String
    private let transport: any HTTPStreamingTransport

    public init(endpoint: URL, token: String, transport: any HTTPStreamingTransport = URLSessionTransport.streaming) {
        self.endpoint = endpoint
        self.token = token
        self.transport = transport
    }

    /// Opens a stream of one event type. A `nil` cursor starts from now; a cursor from an
    /// earlier stream catches up on what T3 Code still keeps.
    public func open(
        _ name: String,
        cursor: String?,
        heartbeat: Duration = .seconds(15)
    ) async throws(MCPError) -> AsyncThrowingStream<EventStreamItem, any Error> {
        let request = Self.request(endpoint: endpoint, token: token, name: name, cursor: cursor, heartbeat: heartbeat)
        let response: HTTPURLResponse
        let lines: AsyncThrowingStream<String, any Error>
        do {
            (response, lines) = try await transport.lines(for: request)
        } catch let error as URLError where error.meansUnreachable {
            throw .unreachable
        } catch {
            throw .transport(error.localizedDescription)
        }

        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw .unauthorized
        default: throw .http(response.statusCode)
        }

        // A JSON body is a reply that ends the request at once, usually an error.
        if response.value(forHTTPHeaderField: "content-type")?.lowercased().hasPrefix("application/json") == true {
            var body = ""
            do {
                for try await line in lines { body += line + "\n" }
            } catch {
                throw .transport(error.localizedDescription)
            }
            let message = try MCPClient.message(
                withID: Self.requestID, in: Data(body.utf8), contentType: "application/json")
            if let error = message.error { throw .rpc(code: error.code, message: error.message) }
            return AsyncThrowingStream { $0.finish() }
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                var parser = ServerSentEventParser()
                do {
                    for try await line in lines {
                        guard let data = parser.feed(line) else { continue }
                        switch try Self.item(from: data) {
                        case .some(.finished):
                            continuation.finish()
                            return
                        case .some(.item(let item)):
                            continuation.yield(item)
                        case nil:
                            continue
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Request

    static let requestID = 1

    static func request(endpoint: URL, token: String, name: String, cursor: String?, heartbeat: Duration)
        -> URLRequest
    {
        let meta: JSONValue = .object([
            "io.modelcontextprotocol/protocolVersion": .string(protocolVersion),
            "io.modelcontextprotocol/clientInfo": .object([
                "name": .string("NotchFleet"), "version": .string(MCPClient.appVersion),
            ]),
            "io.modelcontextprotocol/clientCapabilities": .object([:]),
        ])
        let body: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": .number(Double(requestID)),
            "method": .string("events/stream"),
            "params": .object([
                "_meta": meta,
                "name": .string(name),
                "arguments": .object([:]),
                "cursor": cursor.map(JSONValue.string) ?? .null,
                "heartbeatMs": .number(Double(heartbeat.components.seconds * 1000)),
            ]),
        ])

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        request.setValue("events/stream", forHTTPHeaderField: "Mcp-Method")
        request.setValue(name, forHTTPHeaderField: "Mcp-Name")
        request.httpBody = try? JSONEncoder().encode(body)
        return request
    }

    // MARK: Parsing

    enum Parsed {
        case item(EventStreamItem)
        case finished
    }

    /// Reads one JSON-RPC message from the stream. `nil` for messages NotchFleet doesn't use.
    static func item(from data: Data) throws(MCPError) -> Parsed? {
        guard let message = try? JSONDecoder().decode(StreamMessage.self, from: data) else { return nil }
        if let method = message.method {
            let params = message.params
            switch method {
            case "notifications/events/active":
                return .item(.active(cursor: params?.cursor, truncated: params?.truncated ?? false))
            case "notifications/events/event":
                guard let params, let eventID = params.eventId, let name = params.name, let data = params.data else {
                    return nil
                }
                return .item(
                    .event(
                        EventOccurrence(
                            eventID: eventID, name: name, timestamp: params.timestamp, data: data, cursor: params.cursor
                        )
                    ))
            case "notifications/events/heartbeat":
                return .item(.heartbeat(cursor: params?.cursor))
            case "notifications/events/error":
                return .item(.error(params?.error?.message ?? "Unknown error"))
            case "notifications/events/terminated":
                throw .rpc(code: params?.error?.code ?? 0, message: params?.error?.message ?? "The stream ended.")
            default:
                return nil
            }
        }
        if message.id == requestID {
            if let error = message.error { throw .rpc(code: error.code, message: error.message) }
            return .finished
        }
        return nil
    }

    private struct StreamMessage: Decodable {
        let id: Int?
        let method: String?
        let params: Params?
        let error: RPCMessage.RPCError?

        struct Params: Decodable {
            let cursor: String?
            let truncated: Bool?
            let eventId: String?
            let name: String?
            let timestamp: String?
            let data: JSONValue?
            let error: RPCMessage.RPCError?
        }
    }
}

/// Something a push stream sent.
public enum EventStreamItem: Hashable, Sendable {
    /// The stream is open. `truncated` means some events were missed since the cursor asked for.
    case active(cursor: String?, truncated: Bool)
    case event(EventOccurrence)
    /// Nothing new. The cursor moves on anyway.
    case heartbeat(cursor: String?)
    /// A problem the stream survived.
    case error(String)
}

/// One event as delivered.
public struct EventOccurrence: Hashable, Sendable {
    public let eventID: String
    public let name: String
    public let timestamp: String?
    public let data: JSONValue
    /// Where the stream is after this event.
    public let cursor: String?

    /// Decodes the event's payload.
    public func decode<Payload: Decodable>(_ type: Payload.Type) throws -> Payload {
        try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(data))
    }
}

/// Collects server-sent event lines into whole `data` payloads, one line at a time.
struct ServerSentEventParser {
    private var data: [Substring] = []

    /// Takes a line. Returns the event's data when the line ends an event.
    mutating func feed(_ line: String) -> Data? {
        if line.isEmpty { return flush() }
        if line.hasPrefix("data:") {
            let value = line.dropFirst(5)
            data.append(value.hasPrefix(" ") ? value.dropFirst() : value)
        }
        return nil
    }

    mutating func flush() -> Data? {
        guard !data.isEmpty else { return nil }
        defer { data.removeAll() }
        return Data(data.joined(separator: "\n").utf8)
    }
}

extension URLSessionTransport: HTTPStreamingTransport {
    /// For push streams: a long quiet time between heartbeats is fine, and each event type
    /// keeps its own connection open.
    public static let streaming = URLSessionTransport(timeout: 45, connectionsPerHost: 12)

    public func lines(for request: URLRequest) async throws -> (
        HTTPURLResponse, AsyncThrowingStream<String, any Error>
    ) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let lines = AsyncThrowingStream<String, any Error> { continuation in
            let task = Task {
                var line: [UInt8] = []
                do {
                    for try await byte in bytes {
                        guard byte == UInt8(ascii: "\n") else {
                            line.append(byte)
                            continue
                        }
                        if line.last == UInt8(ascii: "\r") { line.removeLast() }
                        continuation.yield(String(decoding: line, as: UTF8.self))
                        line.removeAll(keepingCapacity: true)
                    }
                    if !line.isEmpty { continuation.yield(String(decoding: line, as: UTF8.self)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (http, lines)
    }
}
