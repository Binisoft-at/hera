import Foundation
import ImageIO
import UniformTypeIdentifiers
import HeraCore

/// The finished file and the notes in it.
struct TestNoteExport: Identifiable {
    struct Source: Sendable {
        let from: URL
        let name: String
    }

    let id = UUID()
    let notes: [UUID]
    let file: URL

    private static var folder: URL { .temporaryDirectory.appending(path: "TestNotesExport", directoryHint: .isDirectory) }

    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    /// Each time in a folder of its own, because the share sheet may still be reading the file before.
    static func zip(_ name: String, text: String, log: String, files: [Source]) throws -> URL {
        let manager = FileManager.default, work = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let inside = work.appending(path: name, directoryHint: .isDirectory), zip = work.appending(path: name + ".zip", directoryHint: .notDirectory)
        try manager.createDirectory(at: inside, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: inside.appending(path: TestNoteBundle.textFile))
        try Data(log.utf8).write(to: inside.appending(path: TestNoteBundle.logFile))
        for file in files where manager.fileExists(atPath: file.from.path) { try manager.copyItem(at: file.from, to: inside.appending(path: file.name)) }
        // Asked for a folder in this way, the system hands out a ZIP file of it, which is gone as soon as the block ends.
        var refusal: NSError?, copying: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: inside, options: .forUploading, error: &refusal) { made in
            copying = Result { try manager.copyItem(at: made, to: zip) }
        }
        if let refusal { throw refusal }
        try copying.get()
        try? manager.removeItem(at: inside)
        #if os(iOS)
        try? manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: zip.path)
        #endif
        return zip
    }
}

/// Pictures for the notes.
enum TestPicture {
    /// In pixels. Enough to read every word of an iPhone's screen.
    static let longest: CGFloat = 2_000

    /// Every picture in a note except one that moves (GIF).
    static func isJPEG(_ file: String) -> Bool { file.lowercased().hasSuffix(".jpg") }

    /// Written anew, so nothing of the original comes along but what can be seen.
    static func jpeg(_ data: Data) -> Data? { CGImageSourceCreateWithData(data as CFData, nil).flatMap { image($0, longest: longest) }.flatMap(jpeg) }

    static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    static func thumbnail(_ file: URL, longest: CGFloat) -> CGImage? { CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { image($0, longest: longest) } }

    private static func image(_ source: CGImageSource, longest: CGFloat) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longest,
        ] as CFDictionary)
    }
}
