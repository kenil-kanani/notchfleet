import Foundation

/// Sends HTTP requests. A protocol so tests can answer without a server.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The real transport. Uses an ephemeral session, so no cookies or caches are kept.
public struct URLSessionTransport: HTTPTransport {
    public static let shared = URLSessionTransport()

    let session: URLSession

    public init(timeout: TimeInterval = 15, connectionsPerHost: Int = 6) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.httpMaximumConnectionsPerHost = connectionsPerHost
        configuration.waitsForConnectivity = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

extension URLError {
    /// Whether the error means nothing is listening, rather than a bad reply.
    public var meansUnreachable: Bool {
        switch code {
        case .cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost,
            .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed:
            true
        default:
            false
        }
    }
}
