#if DEBUG && os(iOS)
import SwiftUI
import BinisoftKit
import HeraCore

/// `-DemoScreen widgets`: every widget in its real size, for the pictures CI takes. "widgets:older" begins with numbers from yesterday,
/// "widgets:empty" with what a widget shows before the first start.
struct DemoWidgets: View {
    @Environment(AppModel.self) private var app

    private enum Part: String, CaseIterable { case today, older, empty }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.page) {
                ForEach(order, id: \.self) { part in
                    let first = entry(.recovery, part), second = entry(.sleep, part)
                    HStack(spacing: Space.page) {
                        home(SmallFace(entry: first), width: 170, height: 170)
                        home(SmallFace(entry: second), width: 170, height: 170)
                    }
                    home(TodayFace(entry: first, isLarge: false), width: 360, height: 170)
                    home(TodayFace(entry: first, isLarge: true), width: 360, height: 380)
                    lock(part)
                }
                // The smallest iPhone, where a long word has the least room.
                home(SmallFace(entry: entry(.sleep, .today)), width: 155, height: 155)
                home(TodayFace(entry: entry(.recovery, .today), isLarge: false), width: 329, height: 155)
                home(SmallFace(entry: entry(.energy, .empty)), width: 155, height: 155)
            }
            .padding(.vertical, Space.section)
            .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
        // A calm wallpaper: a widget is a card in the colour of `Palette.card` and has to stand out from it.
        .background(Palette.raised.ignoresSafeArea())
    }

    private var order: [Part] {
        let detail = LaunchOptions.current.screen?.split(separator: ":").dropFirst().first
        guard let first = detail.flatMap({ Part(rawValue: String($0)) }) else { return Part.allCases }
        return [first] + Part.allCases.filter { $0 != first }
    }

    /// The faces of the Lock Screen, which is dark behind them in both looks.
    private func lock(_ part: Part) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            InlineFace(entry: entry(.recovery, part)).font(.footnote.weight(.semibold)).lineLimit(1)
            HStack(spacing: Space.medium) {
                CircularFace(entry: entry(.recovery, part)).frame(width: 58, height: 58)
                CircularFace(entry: entry(.energy, part)).frame(width: 58, height: 58)
                RectangularFace(entry: entry(.recovery, part)).frame(width: 160, height: 72)
            }
        }
        .foregroundStyle(.white)
        .padding(Space.large)
        .frame(width: 360, alignment: .leading)
        .background(Palette.background, in: .rect(cornerRadius: Space.corner, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func home(_ face: some View, width: CGFloat, height: CGFloat) -> some View {
        face
            .padding(Space.large)
            .frame(width: width, height: height)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
    }

    /// The made-up person's days take a while to work out on the first start. Until then the sample of the widget gallery stands here, so no picture is empty.
    private func entry(_ kind: ScoreKind, _ part: Part) -> FaceEntry {
        let now = Date()
        guard part != .empty else { return FaceEntry(date: now, snapshot: nil, kind: kind) }
        let snapshot = (app.moment?.snapshot(persona: app.buddy.persona) ?? .sample(now: now)).forWidgets
        return FaceEntry(date: part == .older ? now.addingTimeInterval(86_400) : now, snapshot: snapshot, kind: kind)
    }
}
#endif
