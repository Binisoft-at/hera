import Foundation
import BinisoftKit
import HeraCore

/// Carries requests to the relay. Without cookies, cache or a second address, and nothing about who or where is ever logged.
struct CircleClient: Sendable {
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.httpShouldSetCookies = false
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        // Otherwise the languages of the phone go along.
        settings.httpAdditionalHeaders = ["Accept-Language": "*"]
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
    }()

    func send(_ request: CircleRelay.Request) async -> CircleRelay.Answer {
        guard request.url.scheme == "https" else { return .failed(-1) }
        var call = URLRequest(url: request.url)
        call.httpMethod = request.method
        call.allHTTPHeaderFields = request.headers
        call.httpBody = request.body
        do {
            let (bytes, response) = try await Self.session.bytes(for: call)
            guard let response = response as? HTTPURLResponse else { return .failed(-1) }
            var body = Data()
            for try await byte in bytes {
                guard body.count < CircleBond.largestParcel else { return .failed(-1) }
                body.append(byte)
            }
            AppLog.info("Relay: \(request.method) \(response.statusCode)", category: "circle")
            return CircleRelay.answer(status: response.statusCode, tag: response.value(forHTTPHeaderField: "ETag"), body: body)
        } catch {
            AppLog.info("Relay: \(request.method) didn't get through (\((error as? URLError)?.code.rawValue ?? 0))", category: "circle")
            return .noNetwork
        }
    }

    /// The word that opens a box goes to the relay and to nobody else.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
