import SwiftUI
import WidgetKit
import HeraCore

/// One ring with its number and the symbol of the score: Lock Screen and watch face. Without the symbol nobody could tell two of them apart
/// on a tinted face. There is no room to say from when a number is, so only today's is shown.
struct CircularFace: View {
    let entry: FaceEntry

    var body: some View {
        let result = entry.result(entry.kind), isAbout = entry.isAbout(entry.kind)
        GeometryReader { space in
            let size = min(space.size.width, space.size.height)
            Gauge(value: result.value ?? 0, in: 0...100) {
                Image(systemName: entry.kind.symbol)
            } currentValueLabel: {
                VStack(spacing: 0) {
                    Text(FaceText.number(result.rounded, isAbout: isAbout)).font(.system(size: size * 0.31, weight: .semibold, design: .rounded)).monospacedDigit()
                    // As high for every score, so that the numbers of two faces side by side stand on one line.
                    Image(systemName: entry.kind.symbol).font(.system(size: size * 0.17, weight: .semibold)).foregroundStyle(entry.kind.ink).frame(height: size * 0.2)
                }
                .fixedSize()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            // This gauge starts with the last colour. The other way round it is the same ring as in the app.
            .tint(Gradient(colors: entry.kind.gradient.reversed()))
            .frame(width: space.size.width, height: space.size.height)
        }
        .privacySensitive()
        .widgetURL(FaceLink.url(entry.kind))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.kind.title)
        .accessibilityValue(FaceText.spoken(result, isAbout: isAbout))
    }
}

/// Three scores by name, each with a small bar and its number.
struct RectangularFace: View {
    let entry: FaceEntry
    private static let kinds: [ScoreKind] = [.recovery, .strain, .sleep]
    /// "Belastung" is the widest name. In a narrower place only this one would get smaller.
    #if os(watchOS)
    private static let font = Font.footnote, nameWidth: CGFloat = 70
    #else
    private static let font = Font.caption, nameWidth: CGFloat = 62
    #endif

    var body: some View {
        let content = entry.content(Self.kinds)
        Group {
            switch content {
            case .today: today
            case .older(let age): older(age)
            case .nothing: nothing
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive(content != .nothing)
        .widgetURL(content == .nothing ? FaceLink.home : FaceLink.url(.recovery))
    }

    private var today: some View {
        // As wide for all three, so that the bars end at one line.
        let width: CGFloat = Self.kinds.contains(where: entry.isAbout) ? 34 : 26
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Self.kinds) { kind in
                let result = entry.result(kind), isAbout = entry.isAbout(kind)
                HStack(spacing: 6) {
                    Text(kind.title).font(Self.font.weight(.semibold)).foregroundStyle(kind.ink).widgetAccentable().frame(width: Self.nameWidth, alignment: .leading)
                    Gauge(value: result.value ?? 0, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity)
                        .tint(Gradient(colors: kind.gradient))
                    Text(FaceText.number(result.rounded, isAbout: isAbout)).font(Self.font.weight(.semibold).monospacedDigit()).frame(width: width, alignment: .trailing)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind.title)
                .accessibilityValue(FaceText.spoken(result, isAbout: isAbout))
            }
        }
    }

    /// Numbers of an earlier day next to each other, so that there is a line for the day. Without bars nobody takes them for today's.
    private func older(_ age: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(FaceText.asOf(age)).font(Self.font.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            HStack(spacing: Space.medium) {
                ForEach(Self.kinds) { kind in
                    let result = entry.lastResult(kind)
                    HStack(spacing: 3) {
                        Image(systemName: kind.symbol).imageScale(.small).foregroundStyle(kind.ink).widgetAccentable()
                        Text(FaceText.number(result.rounded, isAbout: false)).monospacedDigit()
                    }
                    .font(Self.font.weight(.semibold))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(kind.title)
                    .accessibilityValue(FaceText.spoken(result))
                }
            }
        }
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(FaceText.openHera, systemImage: ScoreKind.recovery.symbol).font(Self.font.weight(.semibold)).widgetAccentable()
            Text(FaceText.thenNumbers).font(Self.font).foregroundStyle(Palette.label).lineLimit(2).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One line above the clock. Next to a long date there is only room for the first number.
struct InlineFace: View {
    let entry: FaceEntry

    var body: some View {
        let content = entry.content([.recovery, .strain])
        Group {
            switch content {
            case .today:
                ViewThatFits {
                    label("\(text(.recovery)) · \(text(.strain))")
                    label(text(.recovery))
                }
            case .older:
                // The one that has a number: without a night with the watch, that is strain.
                let kind = [ScoreKind.recovery, .strain].first { entry.lastResult($0).state.hasNumber } ?? .recovery
                label("\(text(kind)) · \(entry.snapshot?.age(at: entry.date, withTime: false) ?? "")", kind)
            case .nothing:
                label(FaceText.openHera)
            }
        }
        .privacySensitive(content != .nothing)
        .widgetURL(content == .nothing ? FaceLink.home : FaceLink.url(.recovery))
    }

    private func label(_ text: String, _ kind: ScoreKind = .recovery) -> some View { Label(text, systemImage: kind.symbol) }
    private func text(_ kind: ScoreKind) -> String { "\(kind.title) \(FaceText.number(entry.lastResult(kind).rounded, isAbout: entry.isAbout(kind)))" }
}

/// The few words faces and widgets have in common.
enum FaceText {
    static var openHera: String { tr("Open Hera", "Hera öffnen") }
    static var thenNumbers: String { tr("Today's numbers then appear here.", "Dann stehen hier deine Werte von heute.") }
    static var openForToday: String { tr("Open Hera for today's numbers.", "Öffne Hera für die Werte von heute.") }
    /// From when a number is that isn't from today.
    static func asOf(_ age: String) -> String { tr("As of \(age)", "Stand: \(age)") }
    /// "82", "≈82" while it may still move, "–" without one. Nothing fits before three digits.
    static func number(_ value: Int?, isAbout: Bool) -> String {
        guard let value else { return "–" }
        return isAbout && value < 100 ? "≈\(value)" : "\(value)"
    }
    /// For VoiceOver, which would read a dash as nothing.
    static func spoken(_ result: ScoreResult, isAbout: Bool = false) -> String {
        guard result.value != nil, result.state.hasNumber else { return tr("No number yet", "Noch kein Wert") }
        let value = result.kind.metric.text(result.value)
        return isAbout ? AboutText.spoken(value) : value
    }
}

enum FaceLink {
    static func url(_ kind: ScoreKind) -> URL? {
        #if os(watchOS)
        URL(string: kind == .energy || kind == .stress ? "hera://energy" : "hera://scores")
        #else
        URL(string: "hera://score/\(kind.rawValue)")
        #endif
    }

    /// Where there is nothing to look at, only the first page can help.
    static var home: URL? {
        #if os(watchOS)
        URL(string: "hera://scores")
        #else
        URL(string: "hera://home")
        #endif
    }
}
