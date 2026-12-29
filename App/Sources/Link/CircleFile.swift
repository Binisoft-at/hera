import Foundation
import SwiftUI
import BinisoftKit
import HeraCore

/// An invitation, an answer or somebody's numbers as a file. Always called the same: the name of a file can be read by everybody on the way.
enum CircleFile {
    private static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "Circle", directoryHint: .isDirectory) }

    static func write(_ letter: CircleLetter) throws -> URL {
        // A folder of its own, because the share sheet may still be reading the file before.
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let url = place.appending(path: "Hera.\(CircleLetter.fileExtension)", directoryHint: .notDirectory)
        #if os(iOS)
        try letter.bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try letter.bytes.write(to: url, options: .atomic)
        #endif
        return url
    }

    /// Not more than a letter can have, whatever the file claims to be.
    static func read(_ url: URL) throws -> Data {
        let isBorrowed = url.startAccessingSecurityScopedResource()
        defer { if isBorrowed { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: CircleLetter.largestFile + 1) ?? Data()
        guard data.count <= CircleLetter.largestFile else { throw CircleError.tooLarge }
        return data
    }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

extension View {
    /// `sent` is called only if the file really went somewhere, because "last sent" has to be true.
    func sharesCircleFile(_ outgoing: Binding<CircleCenter.Outgoing?>, sent: @escaping (CircleCenter.Outgoing) -> Void) -> some View {
        #if os(iOS)
        sharesFile(outgoing, at: \.file, sent: sent)
        #else
        // The Mac reads and never sends.
        self
        #endif
    }
}
