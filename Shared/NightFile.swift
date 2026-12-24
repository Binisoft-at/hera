import Foundation
import HeraCore

/// `NightContext` on its way from the iPhone to the watch, compressed.
enum NightFile {
    /// A Date in the metadata of the file.
    static let madeAt = "night.madeAt"

    static func pack(_ context: NightContext) throws -> Data {
        try (JSONEncoder().encode(context) as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack(_ data: Data) throws -> NightContext {
        try JSONDecoder().decode(NightContext.self, from: (data as NSData).decompressed(using: .lzfse) as Data)
    }
}
