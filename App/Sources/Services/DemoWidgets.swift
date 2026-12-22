#if DEBUG && os(iOS)
import SwiftUI
import HeraCore

/// `-DemoScreen widgets`: every widget in its real size, for the pictures CI takes.
struct DemoWidgets: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack(spacing: 22) {
                    home(SmallFace(entry: entry(.recovery)), width: 170, height: 170)
                    home(SmallFace(entry: entry(.sleep)), width: 170, height: 170)
                }
                home(TodayFace(entry: entry(.recovery), isLarge: false), width: 364, height: 170)
                home(TodayFace(entry: entry(.recovery), isLarge: true), width: 364, height: 382)
                HStack(spacing: 22) {
                    home(SmallFace(entry: FaceEntry(date: Date(), snapshot: nil)), width: 170, height: 170)
                    lock
                }
                // The smallest iPhone, where a long word has the least room, and a morning before the first numbers.
                home(SmallFace(entry: entry(.sleep)), width: 155, height: 155)
                home(TodayFace(entry: entry(.recovery), isLarge: false), width: 329, height: 155)
                home(TodayFace(entry: FaceEntry(date: Date(), snapshot: nil), isLarge: false), width: 364, height: 170)
            }
            .padding(.vertical, 70)
            .frame(maxWidth: .infinity)
        }
        .background(LinearGradient(colors: [.indigo, .teal, .orange], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    private var lock: some View {
        VStack(alignment: .leading, spacing: 14) {
            InlineFace(entry: entry(.recovery)).font(.footnote.weight(.semibold)).lineLimit(1)
            HStack(spacing: 10) {
                CircularFace(entry: entry(.recovery)).frame(width: 58, height: 58)
                CircularFace(entry: entry(.energy)).frame(width: 58, height: 58)
            }
            RectangularFace(entry: entry(.recovery)).frame(width: 160, height: 72)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(width: 170)
    }

    private func home(_ face: some View, width: CGFloat, height: CGFloat) -> some View {
        face
            .padding(16)
            .frame(width: width, height: height)
            .background(Palette.card, in: .rect(cornerRadius: 26, style: .continuous))
    }

    private func entry(_ kind: ScoreKind) -> FaceEntry { FaceEntry(date: Date(), snapshot: app.moment?.snapshot(persona: app.buddy.persona).forWidgets, kind: kind) }
}
#endif
