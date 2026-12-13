import Foundation
import Network
import os

/// A one-shot web server on 127.0.0.1 that receives the browser's redirect after you approve
/// NotchFleet on T3 Code's page (RFC 8252 §7.3). It listens on a random port and only on
/// the loopback interface, so nothing else on the network can reach it.
public final class LoopbackServer: @unchecked Sendable {
    // State is guarded by `state`; the listener and connections only run on `queue`.
    private let listener: NWListener
    private let queue = DispatchQueue(label: "app.notchfleet.loopback")
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let page: @Sendable (URL) -> String

    private struct State {
        var callback: URL?
        var waiter: CheckedContinuation<URL, any Error>?
        var stopped = false
    }

    /// Where the browser should come back to.
    public var redirectURI: URL {
        URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)\(OAuth.redirectPath)")!
    }

    /// Starts listening. `page` returns the HTML shown in the browser for a callback.
    public static func start(page: @escaping @Sendable (URL) -> String = CallbackPage.html(for:)) async throws
        -> LoopbackServer
    {
        let server = try LoopbackServer(page: page)
        try await server.listen()
        return server
    }

    private init(page: @escaping @Sendable (URL) -> String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        listener = try NWListener(using: parameters)
        self.page = page
    }

    private func listen() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let resume = { @Sendable (result: Result<Void, any Error>) in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(with: result) }
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: resume(.success(()))
                case .failed(let error): resume(.failure(error))
                case .cancelled: resume(.failure(CancellationError()))
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
        }
    }

    deinit {
        listener.cancel()
    }

    /// Waits for the browser to come back, and returns the full redirect URL.
    public func waitForCallback() async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
                let ready: Result<URL, any Error>? = state.withLock { state in
                    if let callback = state.callback { return .success(callback) }
                    if state.stopped { return .failure(CancellationError()) }
                    state.waiter = continuation
                    return nil
                }
                if let ready { continuation.resume(with: ready) }
            }
        } onCancel: {
            stop()
        }
    }

    /// Stops listening. A pending wait ends with `CancellationError`.
    public func stop() {
        let waiter = state.withLock { state in
            state.stopped = true
            defer { state.waiter = nil }
            return state.waiter
        }
        listener.cancel()
        waiter?.resume(throwing: CancellationError())
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) {
            [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let target = Self.requestTarget(in: buffer) {
                self.respond(to: target, on: connection)
            } else if isComplete || error != nil || buffer.count > 65_536 {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func respond(to target: String, on connection: NWConnection) {
        guard let url = URL(string: target, relativeTo: redirectURI)?.absoluteURL,
            url.path == OAuth.redirectPath
        else {
            return send(status: "404 Not Found", body: "", on: connection)
        }
        send(status: "200 OK", body: page(url), on: connection)

        let waiter = state.withLock { state -> CheckedContinuation<URL, any Error>? in
            guard state.callback == nil, !state.stopped else { return nil }
            state.callback = url
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: url)
    }

    private func send(status: String, body: String, on connection: NWConnection) {
        let bytes = Data(body.utf8)
        let head = [
            "HTTP/1.1 \(status)",
            "Content-Type: text/html; charset=utf-8",
            "Content-Length: \(bytes.count)",
            "Cache-Control: no-store",
            "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'",
            "Connection: close",
            "", "",
        ].joined(separator: "\r\n")
        connection.send(
            content: Data(head.utf8) + bytes,
            completion: .contentProcessed { _ in connection.cancel() }
        )
    }

    /// The path and query from an HTTP request's first line, once the headers have arrived.
    static func requestTarget(in data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8), text.contains("\r\n\r\n"),
            let line = text.split(separator: "\r\n", maxSplits: 1).first
        else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/") else { return nil }
        return String(parts[1])
    }
}

/// The page the browser shows after the approval page sends it back to NotchFleet.
public enum CallbackPage {
    public static func html(for callback: URL) -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let error = items.first { $0.name == "error" }?.value
        let title = error == nil ? "Approved" : "NotchFleet wasn't connected"
        let message =
            error == nil
            ? "You can close this tab and go back to NotchFleet."
            : "You can close this tab. To try again, start from NotchFleet."
        let eyes =
            error == nil
            ? #"<rect x="0" y="2" width="5" height="8" rx="2.5"/><rect x="11" y="2" width="5" height="8" rx="2.5"/>"#
            : #"<rect x="0" y="6.15" width="5.6" height="1.7" rx=".85"/><rect x="10.4" y="6.15" width="5.6" height="1.7" rx=".85"/>"#
        return """
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>NotchFleet</title>
            <style>
            :root { color-scheme: dark; }
            body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #000;
              color: #f5f5f5; font: 15px/1.5 -apple-system, BlinkMacSystemFont, system-ui, sans-serif; }
            main { width: min(360px, calc(100vw - 32px)); padding: 32px 28px; border-radius: 16px; text-align: center;
              background: #111; box-shadow: inset 0 0 0 1px rgba(255,255,255,.1); }
            .peek { width: 88px; height: 44px; margin: 0 auto 20px; border-radius: 0 0 18px 18px; background: #000;
              box-shadow: inset 0 0 0 1px rgba(255,255,255,.14); display: grid; place-items: center; }
            svg { width: 38px; height: 28px; fill: #fff; filter: drop-shadow(0 0 4px rgba(96,165,250,.8)); }
            h1 { margin: 0 0 6px; font-size: 20px; font-weight: 600; letter-spacing: -.01em; }
            p { margin: 0; color: #a3a3a3; }
            </style>
            </head>
            <body>
            <main>
            <div class="peek"><svg viewBox="0 0 16 14" aria-hidden="true">\(eyes)</svg></div>
            <h1>\(title)</h1>
            <p>\(message)</p>
            </main>
            </body>
            </html>
            """
    }
}
