import Foundation

/// What travels from person to person, as a link, a QR code or a file: the same bytes everywhere.
public enum CircleLetter: Equatable, Sendable {
    case invite(CircleInvite)
    /// The answer to the invitation with this reply box. By hand the first parcel comes along, which saves one message.
    case reply(invite: Data, sealed: Data, parcel: Data? = nil)
    /// A parcel for the box with this address. Only for sending by hand; on the relay the address is enough.
    case parcel(box: Data, sealed: Data)

    /// "HC", so a file with the wrong ending is noticed at once.
    private static let mark = Data([0x48, 0x43])
    public static let fileExtension = "heracard"
    /// Nothing larger is even read.
    public static let largestFile = 100_000

    public var bytes: Data {
        switch self {
        case .invite(let invite): Self.mark + Data([1]) + invite.bytes
        case .reply(let invite, let sealed, let parcel):
            Self.mark + Data([2]) + invite + Data.bigEndian(UInt64(sealed.count), bytes: 2) + sealed + (parcel ?? Data())
        case .parcel(let box, let sealed): Self.mark + Data([3]) + box + sealed
        }
    }

    public init(bytes: Data, for app: CircleApp) throws {
        guard bytes.count <= Self.largestFile else { throw CircleError.tooLarge }
        var reader = ByteReader(bytes)
        guard try reader.take(2) == Self.mark else { throw CircleError.unreadable }
        switch try reader.byte() {
        case 1: self = .invite(try CircleInvite(bytes: reader.all(), for: app))
        case 2:
            let invite = try reader.take(16), length = Int(try reader.take(2).bigEndianValue), sealed = try reader.take(length), parcel = reader.all()
            self = .reply(invite: invite, sealed: sealed, parcel: parcel.isEmpty ? nil : parcel)
        case 3: self = .parcel(box: try reader.take(16), sealed: reader.all())
        default: throw CircleError.newerVersion
        }
    }

    // MARK: Links

    /// The bytes stand behind "#". A browser never sends that part, so neither the relay nor a link preview sees the secret.
    /// - Parameter host: nil = without a relay, a link only the app itself understands.
    public func link(host: String?, scheme: String = "hera") -> URL {
        URL(string: host.map { "https://\($0)/i#\(bytes.linkText)" } ?? "\(scheme)://circle/\(bytes.linkText)")!
    }

    /// Also reads a pasted text with words around the link.
    public init(text: String, for app: CircleApp) throws {
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" }) {
            guard let mark = word.range(of: "/i#")?.upperBound ?? word.range(of: "://circle/")?.upperBound else { continue }
            let code = word[mark...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
            guard let bytes = Data(linkText: String(code)) else { throw CircleError.unreadable }
            self = try CircleLetter(bytes: bytes, for: app)
            return
        }
        throw CircleError.unreadable
    }
}
