import Foundation
import Testing

@testable import NotchFleetKit

/// Answers a push stream request with fixed lines, and remembers the request.
final class FakeStream: HTTPStreamingTransport, @unchecked Sendable {
    let status: Int
    let contentType: String
    let body: [String]
    private(set) var request: URLRequest?

    init(status: Int = 200, contentType: String = "text/event-stream", body: [String]) {
        self.status = status
        self.contentType = contentType
        self.body = body
    }

    func lines(for request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<String, any Error>) {
        self.request = request
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": contentType])!
        let lines = body
        return (
            response,
            AsyncThrowingStream { continuation in
                for line in lines { continuation.yield(line) }
                continuation.finish()
            }
        )
    }

    /// Server-sent event lines for JSON-RPC messages, the way T3 Code frames them.
    static func frames(_ messages: String...) -> [String] {
        messages.flatMap { ["data: \($0)", ""] }
    }
}

struct EventStreamTests {
    private let endpoint = URL(string: "http://127.0.0.1:3773/mcp")!

    private func collect(_ stream: AsyncThrowingStream<EventStreamItem, any Error>) async throws -> [EventStreamItem] {
        var items: [EventStreamItem] = []
        for try await item in stream { items.append(item) }
        return items
    }

    @Test func asksForTheStreamOnTheStatelessRevision() throws {
        let request = MCPEventStream.request(
            endpoint: endpoint, token: "secret-token", name: "thread.needs_input", cursor: "c-7",
            heartbeat: .seconds(15))

        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
        #expect(request.value(forHTTPHeaderField: "MCP-Protocol-Version") == "2026-07-28")
        #expect(request.value(forHTTPHeaderField: "Mcp-Method") == "events/stream")
        #expect(request.value(forHTTPHeaderField: "Mcp-Name") == "thread.needs_input")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json, text/event-stream")

        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(request.httpBody))
        guard case .object(let message) = body, case .object(let params)? = message["params"],
            case .object(let meta)? = params["_meta"]
        else {
            Issue.record("The body isn't a JSON-RPC request")
            return
        }
        #expect(message["method"] == .string("events/stream"))
        #expect(params["name"] == .string("thread.needs_input"))
        #expect(params["cursor"] == .string("c-7"))
        #expect(params["heartbeatMs"] == .number(15_000))
        #expect(meta["io.modelcontextprotocol/protocolVersion"] == .string("2026-07-28"))
        #expect(meta["io.modelcontextprotocol/clientCapabilities"] == .object([:]))
    }

    @Test func startsFromNowWithoutACursor() throws {
        let request = MCPEventStream.request(
            endpoint: endpoint, token: "t", name: "thread.run_settled", cursor: nil, heartbeat: .seconds(15))
        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(request.httpBody))
        guard case .object(let message) = body, case .object(let params)? = message["params"] else {
            Issue.record("The body isn't a JSON-RPC request")
            return
        }
        #expect(params["cursor"] == .null)
    }

    @Test func readsActiveEventsAndHeartbeats() async throws {
        let transport = FakeStream(
            body: FakeStream.frames(
                #"{"jsonrpc":"2.0","method":"notifications/events/active","params":{"cursor":"c-1","truncated":false,"heartbeatMs":15000}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/events/event","params":{"eventId":"evt_1","name":"thread.run_settled","timestamp":"2026-12-13T08:00:00.000Z","data":{"type":"thread.run_settled"},"cursor":"c-2"}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/events/heartbeat","params":{"cursor":"c-3"}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/events/error","params":{"error":{"code":-32603,"message":"Hiccup"}}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/progress","params":{}}"#,
                #"{"jsonrpc":"2.0","id":1,"result":{"resultType":"complete"}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/events/heartbeat","params":{"cursor":"after-the-end"}}"#
            ))
        let stream = try await MCPEventStream(endpoint: endpoint, token: "t", transport: transport)
            .open("thread.run_settled", cursor: nil)
        let items = try await collect(stream)

        #expect(
            items == [
                .active(cursor: "c-1", truncated: false),
                .event(
                    EventOccurrence(
                        eventID: "evt_1", name: "thread.run_settled", timestamp: "2026-12-13T08:00:00.000Z",
                        data: .object(["type": .string("thread.run_settled")]), cursor: "c-2")),
                .heartbeat(cursor: "c-3"),
                .error("Hiccup"),
            ])
    }

    @Test func aTerminatedStreamFails() async throws {
        let transport = FakeStream(
            body: FakeStream.frames(
                #"{"jsonrpc":"2.0","method":"notifications/events/active","params":{"cursor":null,"truncated":true,"heartbeatMs":15000}}"#,
                #"{"jsonrpc":"2.0","method":"notifications/events/terminated","params":{"error":{"code":-32003,"message":"Access revoked"}}}"#
            ))
        let stream = try await MCPEventStream(endpoint: endpoint, token: "t", transport: transport)
            .open("thread.needs_input", cursor: nil)

        var items: [EventStreamItem] = []
        await #expect(throws: MCPError.rpc(code: -32003, message: "Access revoked")) {
            for try await item in stream { items.append(item) }
        }
        #expect(items == [.active(cursor: nil, truncated: true)])
    }

    @Test func aRefusedSignInIsUnauthorized() async {
        let transport = FakeStream(
            status: 401, contentType: "application/json", body: [#"{"error":"invalid_mcp_credential"}"#])
        await #expect(throws: MCPError.unauthorized) {
            _ = try await MCPEventStream(endpoint: endpoint, token: "t", transport: transport).open("x", cursor: nil)
        }
    }

    @Test func aJSONErrorReplyIsAnError() async {
        let transport = FakeStream(
            contentType: "application/json",
            body: [#"{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"Method not found: events/stream"}}"#])
        await #expect(throws: MCPError.rpc(code: -32601, message: "Method not found: events/stream")) {
            _ = try await MCPEventStream(endpoint: endpoint, token: "t", transport: transport).open("x", cursor: nil)
        }
    }

    @Test func joinsMultilineData() {
        var parser = ServerSentEventParser()
        #expect(parser.feed("event: message") == nil)
        #expect(parser.feed("data: {\"a\":") == nil)
        #expect(parser.feed("data:1}") == nil)
        #expect(parser.feed("") == Data("{\"a\":\n1}".utf8))
        #expect(parser.feed("") == nil)
    }
}

struct ThreadEventTests {
    private func decode(_ json: String) throws -> ThreadEvent {
        try JSONDecoder().decode(ThreadEvent.self, from: Data(json.utf8))
    }

    private let envelope =
        #""id":"m-1","occurredAt":"2026-12-13T08:00:00.250Z","projectId":"p","threadId":"t-1","parentThreadId":null,"actor":{"type":"agent"},"isSubagentChild":false"#

    @Test func readsAQuestion() throws {
        let event = try decode(#"{\#(envelope),"type":"thread.needs_input","requestId":"r-1","kind":"user_input"}"#)
        #expect(event.kind == .needsInput(requestID: "r-1", input: .userInput))
        #expect(event.threadID == "t-1")
        #expect(event.occurredAt == Date(timeIntervalSince1970: 1_797_148_800.25))
    }

    @Test func readsTheOtherThreadEvents() throws {
        #expect(
            try decode(#"{\#(envelope),"type":"thread.needs_input","requestId":"r-2","kind":"approval"}"#).kind
                == .needsInput(requestID: "r-2", input: .approval))
        #expect(
            try decode(
                #"{\#(envelope),"type":"thread.input_resolved","requestId":"r-2","kind":"approval","resolution":"resolved"}"#
            ).kind == .inputResolved(requestID: "r-2"))
        let settled = try decode(#"{\#(envelope),"type":"thread.run_settled","runId":"run-1","outcome":"failed"}"#)
        #expect(settled.kind == .runSettled(.failed))
        #expect(settled.runID == "run-1")
        #expect(
            try decode(#"{\#(envelope),"type":"thread.guest_request","shareId":"s","guestMessageId":"g-1"}"#).kind
                == .guestRequest(messageID: "g-1"))
        #expect(
            try decode(
                #"{\#(envelope),"type":"thread.guest_request_resolved","shareId":"s","guestMessageId":"g-1","resolution":"sent"}"#
            ).kind == .guestRequestResolved(messageID: "g-1"))
    }

    @Test func readsWhoAsked() throws {
        let guestEnvelope = envelope.replacingOccurrences(
            of: #""actor":{"type":"agent"}"#, with: #""actor":{"type":"guest","id":"s","label":" Maya "}"#)
        let guest = try decode(
            #"{\#(guestEnvelope),"type":"thread.guest_request","shareId":"s","guestMessageId":"g-1"}"#)
        #expect(guest.actorName == "Maya")
        // A guest who gave no name, and an agent, have none.
        let unnamed = envelope.replacingOccurrences(
            of: #""actor":{"type":"agent"}"#, with: #""actor":{"type":"guest"}"#)
        #expect(
            try decode(#"{\#(unnamed),"type":"thread.guest_request","shareId":"s","guestMessageId":"g-1"}"#).actorName
                == nil)
        #expect(
            try decode(#"{\#(envelope),"type":"thread.run_settled","runId":"r","outcome":"failed"}"#).actorName == nil)
    }

    @Test func skipsOtherEvents() {
        #expect(throws: DecodingError.self) {
            try decode(#"{\#(envelope),"type":"pr.watch_wake","outcome":"updated"}"#)
        }
    }

    @Test func notesSubagents() throws {
        let event = try decode(
            #"{"id":"m","occurredAt":"2026-12-13T08:00:00Z","threadId":"t","isSubagentChild":true,"type":"thread.run_settled","outcome":"completed"}"#
        )
        #expect(event.isSubagentChild)
    }
}

struct ThreadSummaryTests {
    @Test func readsTheThreadList() throws {
        let json = #"""
            {"projectId":null,"currentThreadId":null,"threads":[
              {"threadId":"t-1","projectId":"p","title":"Fix the build","status":"running","waitingForInput":false,
               "parentThreadId":null,"relationshipToParent":null,"runtimeMode":"full-access","updatedAt":"2026-12-13T07:58:12.159Z"},
              {"threadId":"t-2","projectId":"p","title":"Ask first","status":"running","waitingForInput":true,"parentThreadId":null,"relationshipToParent":null},
              {"threadId":"t-5","projectId":"p","title":"Long build","status":"waiting","waitingForInput":false,"parentThreadId":null,"relationshipToParent":null},
              {"threadId":"t-3","projectId":"p","title":"Helper","status":"running","waitingForInput":false,
               "parentThreadId":"t-1","relationshipToParent":"subagent"},
              {"threadId":"t-4","projectId":"p","title":"Future","status":"hibernating","parentThreadId":null,"relationshipToParent":"fork"}
            ],"nextCursor":null,"total":4}
            """#
        let list = try JSONDecoder().decode(ThreadList.self, from: Data(json.utf8))

        #expect(list.threads.map(\.threadID) == ["t-1", "t-2", "t-5", "t-3", "t-4"])
        // t-5 waits on its own background work, not on a person, so it's still working.
        #expect(list.threads.map(\.isWorking) == [true, false, true, true, false])
        #expect(list.threads.map(\.isWaiting) == [false, true, false, false, false])
        #expect(list.threads.map(\.isSubagent) == [false, false, false, true, false])
        #expect(list.threads[4].status == .unknown)
        #expect(list.threads[0].updatedAt != nil)
    }

    @Test func aRunningThreadWaitingForInputIsWaiting() {
        let thread = ThreadSummary(threadID: "t", status: .running, waitingForInput: true)
        #expect(thread.isWaiting)
        #expect(!thread.isWorking)
    }
}
