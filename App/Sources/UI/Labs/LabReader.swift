import Foundation
import CoreGraphics
import CryptoKit
import ImageIO
import PDFKit
import Vision
import HeraCore

/// A file, a photo or the text of a report, in memory only.
struct LabFile: Sendable {
    enum Kind: Sendable { case pdf, image, text }
    var kind: Kind
    var data: Data
    /// To say which one couldn't be read. nil for something without a name, like a photo.
    var name: String?
}

/// Turns PDFs and photos into pieces of text with their places. PDFKit and Vision do it on this device: nothing is sent anywhere,
/// and nothing is written to disk.
enum LabReader {
    /// Pictures never change after they were made, so they may cross to the main thread.
    struct Reading: @unchecked Sendable {
        var fragments: [LabFragment] = []
        /// Small pictures of the pages, to compare a row with the paper. They live as long as the review page.
        var pictures: [Int: CGImage] = [:]
        var hash: String?
        var pageCount = 0
        var hasMorePages = false
        /// Photos that couldn't be opened, 1 = the first one.
        var unread: [Int] = []

        /// A long file doesn't need all its pictures in memory.
        mutating func keep(_ picture: @autoclosure () -> CGImage?, page: Int) {
            if page < 12 { pictures[page] = picture() }
        }
    }

    enum Problem: Error {
        case unreadable, locked, noText

        var text: String {
            switch self {
            case .unreadable: tr("This file can't be opened. Try a PDF or a photo.", "Diese Datei lässt sich nicht öffnen. Versuch ein PDF oder ein Foto.")
            case .locked: tr("The password doesn't open this PDF.", "Das Passwort öffnet dieses PDF nicht.")
            case .noText: tr("No text found. Take the photo from above, in good light, so that the table fills the picture.",
                             "Kein Text gefunden. Fotografiere von oben, bei gutem Licht, so dass die Tabelle das Bild füllt.")
            }
        }
    }

    static let maxPages = 30
    static let maxBytes = 80_000_000

    /// All files together are one report. `hasValues` says whether pieces of text hold a result, `progress` goes from 0 to 1.
    static func read(_ files: [LabFile], password: String?, hasValues: ([LabFragment]) -> Bool, progress: @Sendable (Double) -> Void) throws -> Reading {
        var reading = Reading()
        var digest = SHA256()
        for (index, file) in files.enumerated() {
            digest.update(data: file.data)
            let share = 1 / Double(files.count), start = Double(index) * share
            switch file.kind {
            case .text: break
            case .pdf: try read(pdf: file.data, password: password, hasValues: hasValues, into: &reading) { progress(start + $0 * share) }
            case .image:
                try Task.checkCancellation()
                guard let image = photo(from: file.data) else { reading.unread.append(index + 1); continue }
                let page = reading.pageCount
                reading.pageCount += 1
                reading.fragments += try recognise(image, page: page)
                reading.keep(small(image), page: page)
                progress(start + share)
            }
        }
        reading.hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
        guard reading.pageCount > 0 else { throw Problem.unreadable }
        guard !reading.fragments.isEmpty else { throw Problem.noText }
        return reading
    }

    static func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }

    // MARK: PDF

    private static func read(pdf data: Data, password: String?, hasValues: ([LabFragment]) -> Bool, into reading: inout Reading, progress: (Double) -> Void) throws {
        guard let document = PDFDocument(data: data) else { throw Problem.unreadable }
        if document.isLocked, !document.unlock(withPassword: password ?? "") { throw Problem.locked }
        let count = min(document.pageCount, maxPages)
        reading.hasMorePages = document.pageCount > maxPages
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let number = reading.pageCount
            reading.pageCount += 1
            // A scan has no text of its own, or only a stamp of the scanner.
            if let words = placedWords(of: page) {
                let size = shownSize(page)
                let own = LabPage.fragments(words, page: number, width: size.width, height: size.height)
                // A long stamp or cover line looks like a page of text, but the values are only in the picture.
                if !hasValues(own), let image = render(page, longSide: 3_200), let seen = try? recognise(image, page: number), hasValues(seen) {
                    reading.fragments += seen
                    reading.keep(small(image), page: number)
                } else {
                    reading.fragments += own
                    reading.keep(render(page, longSide: 1_500), page: number)
                }
            } else if let image = render(page, longSide: 3_200) {
                reading.fragments += try recognise(image, page: number)
                reading.keep(small(image), page: number)
            }
            progress(Double(index + 1) / Double(max(1, count)))
        }
    }

    /// Every word with its place on the page as it is shown. nil when the page has hardly any text or the places can't be trusted;
    /// then the picture of the page is read instead.
    private static func placedWords(of page: PDFPage) -> [LabWord]? {
        guard let text = page.string, text.count > 40 else { return nil }
        let string = text as NSString
        var words: [LabWord] = []
        var wrong = 0, position = 0
        while position < string.length {
            let rest = NSRange(location: position, length: string.length - position)
            let start = string.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, options: [], range: rest)
            guard start.location != NSNotFound else { break }
            let after = NSRange(location: start.location, length: string.length - start.location)
            let space = string.rangeOfCharacter(from: .whitespacesAndNewlines, options: [], range: after)
            let end = space.location == NSNotFound ? string.length : space.location
            let range = NSRange(location: start.location, length: end - start.location)
            position = end
            let word = string.substring(with: range)
            guard let selection = page.selection(for: range), selection.string?.trimmingCharacters(in: .whitespacesAndNewlines) == word else { wrong += 1; continue }
            let place = shown(selection.bounds(for: page), on: page)
            guard place.width > 0, place.height > 0 else { wrong += 1; continue }
            words.append(LabWord(word, x: place.minX, y: place.minY, width: place.width, height: place.height))
        }
        guard words.count >= 8, wrong * 10 <= words.count else { return nil }
        return words
    }

    /// The size of the page as a person sees it, after its rotation.
    private static func shownSize(_ page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return page.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    /// From page space (origin at the bottom, not rotated) to the shown page with its origin at the top.
    private static func shown(_ rect: CGRect, on page: PDFPage) -> CGRect {
        let box = page.bounds(for: .cropBox)
        let x = rect.minX - box.minX, y = rect.minY - box.minY
        switch ((page.rotation % 360) + 360) % 360 {
        case 90: return CGRect(x: y, y: x, width: rect.height, height: rect.width)
        case 180: return CGRect(x: box.width - x - rect.width, y: y, width: rect.width, height: rect.height)
        case 270: return CGRect(x: box.height - y - rect.height, y: box.width - x - rect.width, width: rect.height, height: rect.width)
        default: return CGRect(x: x, y: box.height - y - rect.height, width: rect.width, height: rect.height)
        }
    }

    private static func render(_ page: PDFPage, longSide: CGFloat) -> CGImage? {
        guard let source = page.pageRef else { return nil }
        let size = shownSize(page)
        guard size.width > 1, size.height > 1 else { return nil }
        let scale = longSide / max(size.width, size.height)
        guard let context = canvas(width: Int(size.width * scale), height: Int(size.height * scale)) else { return nil }
        context.scaleBy(x: scale, y: scale)
        let area = CGRect(origin: .zero, size: size)
        context.concatenate(source.getDrawingTransform(.cropBox, rect: area, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(source)
        return context.makeImage()
    }

    // MARK: Photos

    /// The photo upright and not larger than Vision needs.
    private static func photo(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3_600,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func small(_ image: CGImage) -> CGImage? {
        let scale = min(1, 1_500 / CGFloat(max(image.width, image.height)))
        let width = Int(CGFloat(image.width) * scale), height = Int(CGFloat(image.height) * scale)
        guard scale < 1, let context = canvas(width: width, height: height) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// A white sheet to draw on.
    private static func canvas(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    /// Without language correction: it would turn "Lp(a)" and "0,5" into words.
    private static func recognise(_ image: CGImage, page: Int) throws -> [LabFragment] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["de-DE", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { line in
            guard let text = line.topCandidates(1).first?.string else { return nil }
            let box = line.boundingBox
            return LabFragment(text, page: page, x: Double(box.minX), bottomY: Double(box.minY), width: Double(box.width), height: Double(box.height))
        }
    }
}
