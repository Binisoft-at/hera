import Foundation

/// The relay as plain requests, so they can be tested without a network. Every answer has one meaning here and nowhere else.
public struct CircleRelay: Sendable {
    public struct Request: Equatable, Sendable {
        public var method: String
        public var url: URL
        public var headers: [String: String]
        public var body: Data?
    }

    public enum Answer: Equatable, Sendable {
        case done
        case parcel(Data, tag: String?)
        case unchanged
        /// Never written, deleted or run out. Also when only a closing is taken there.
        case nothing
        /// An invitation that somebody has already answered.
        case taken
        /// Too many requests, or the free day is used up. Try again later.
        case busy
        case failed(Int)

        public static let noNetwork = Answer.failed(0)
    }

    private let host: String

    /// What an invitation is replaced with once it is used or taken back: nobody can answer it any more, and the name is gone.
    public static let closed = Data([0])
    /// The same, with the first bytes of the answer that counted. They are random and tell only the person who sent it that it was theirs.
    public static func closed(after answer: Data) -> Data { closed + answer.prefix(12) }
    public static let longestClosing = 13

    /// nil when the app was built without a relay.
    public init?(host: String?) {
        guard let host, host.contains("."), !host.contains("$"), URL(string: "https://\(host)/") != nil else { return nil }
        self.host = host
    }

    private func request(_ method: String, _ box: CircleBox, _ more: [String: String] = [:], body: Data? = nil) -> Request {
        let headers = ["Authorization": "Bearer \(box.token.hex)", "User-Agent": "Binisoft-Circle/1"].merging(more) { _, new in new }
        return Request(method: method, url: URL(string: "https://\(host)/v1/box/\(box.id.hex)")!, headers: headers, body: body)
    }

    /// - Parameter first: only when nothing is there yet.
    public func put(_ data: Data, in box: CircleBox, first: Bool = false) -> Request {
        request("PUT", box, ["Content-Type": "application/octet-stream"].merging(first ? ["If-None-Match": "*"] : [:]) { a, _ in a }, body: data)
    }

    public func get(_ box: CircleBox, known tag: String?) -> Request { request("GET", box, tag.map { ["If-None-Match": $0] } ?? [:]) }
    public func delete(_ box: CircleBox) -> Request { request("DELETE", box) }

    public static func answer(status: Int, tag: String?, body: Data) -> Answer {
        switch status {
        case 200: body.isEmpty ? .nothing : .parcel(body, tag: tag)
        case 204: .done
        case 304: .unchanged
        case 404: .nothing
        case 412: .taken
        case 429, 503: .busy
        default: .failed(status)
        }
    }
}
