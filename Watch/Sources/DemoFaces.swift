import SwiftUI
import HeraCore

/// `-DemoScreen faces`: the complications in about the size they have on a watch face, for the pictures CI takes. Nobody can put one on the face
/// of a simulator from a script. The one for the corner is missing, because only the system can bend it.
struct DemoFaces: View {
    let snapshot: HeraSnapshot?

    var body: some View {
        VStack(spacing: Space.medium) {
            InlineFace(entry: entry(.recovery)).font(.footnote.weight(.semibold)).lineLimit(1)
            RectangularFace(entry: entry(.recovery)).frame(width: 184 * WatchSize.scale, height: 76 * WatchSize.scale)
            HStack(spacing: Space.medium) {
                CircularFace(entry: entry(.sleep)).frame(width: size, height: size)
                CircularFace(entry: entry(.energy)).frame(width: size, height: size)
                HealthCircularFace(entry: HealthEntry(date: Date(), health: snapshot?.health)).frame(width: size, height: size)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var size: CGFloat { 52 * WatchSize.scale }
    /// A complication only knows what `WidgetBridge` keeps for it.
    private func entry(_ kind: ScoreKind) -> FaceEntry { FaceEntry(date: Date(), snapshot: snapshot?.forWidgets, kind: kind) }
}
