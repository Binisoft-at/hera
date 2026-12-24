import SwiftUI
import CoreImage.CIFilterBuiltins
import HeraCore

/// A link as a square for the camera of somebody next to you. Always black on white: cameras don't like it the other way round.
struct QRCode: View {
    let text: String

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 220, height: 220)
                .padding(Space.large)
                .background(.white, in: .rect(cornerRadius: Space.page, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel(tr("QR code of your invitation", "QR-Code deiner Einladung"))
                .accessibilityAddTraits(.isImage)
        }
    }

    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
