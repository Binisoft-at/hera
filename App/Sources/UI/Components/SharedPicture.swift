import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Turns a view into the PNG file that is shared.
enum SharedPicture {
    enum Failure: Error { case noImage }

    static let scale: CGFloat = 3

    /// Always in light colours: whoever gets the picture sees the same as the person who sends it.
    @MainActor static func image(of view: some View) -> CGImage? {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = scale
        return renderer.cgImage
    }

    @MainActor static func png(of view: some View) throws -> Data {
        guard let image = image(of: view) else { throw Failure.noImage }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { throw Failure.noImage }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw Failure.noImage }
        return data as Data
    }
}
