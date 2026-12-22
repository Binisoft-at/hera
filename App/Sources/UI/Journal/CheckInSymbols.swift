import SwiftUI
import HeraCore

extension CheckIn.Item {
    var tint: Color {
        switch self {
        case .energy: ScoreKind.energy.ink
        case .body: ScoreKind.recovery.ink
        case .mood: ScoreKind.stress.ink
        }
    }

    /// A word for each of the five steps, so the symbols are never the only signal.
    func word(_ step: Int) -> String {
        switch (self, step) {
        case (_, 3): tr("In between", "Mittel")
        case (.energy, 2): tr("A little", "Wenig")
        case (.body, 2): tr("Tired", "Müde")
        case (.mood, 2): tr("Not so good", "Nicht so gut")
        case (_, 4): tr("Good", "Gut")
        case (_, ...1): ends.low
        default: ends.high
        }
    }
}

/// One of five friendly symbols: a battery that fills, a figure that starts to move, a face that starts to smile.
struct CheckInSymbol: View {
    let item: CheckIn.Item
    let step: Int
    var size: CGFloat = 22

    private static let batteries = ["battery.0percent", "battery.25percent", "battery.50percent", "battery.75percent", "battery.100percent"]
    private static let figures = ["bed.double.fill", "figure.stand", "figure.walk", "figure.run", "figure.dance"]

    private var index: Int { min(max(step, 1), 5) - 1 }

    var body: some View {
        Group {
            switch item {
            case .energy: Image(systemName: Self.batteries[index]).font(.system(size: size * 0.82, weight: .medium))
            case .body: Image(systemName: Self.figures[index]).font(.system(size: size * 0.86, weight: .medium))
            case .mood: MoodFace(bend: CGFloat(index - 2) / 2).stroke(style: StrokeStyle(lineWidth: max(1.6, size * 0.085), lineCap: .round))
                .frame(width: size, height: size)
            }
        }
        .frame(width: size * 1.35, height: size * 1.2)
        .accessibilityHidden(true)
    }
}

/// A round face. `bend` goes from −1 (corners of the mouth down) to 1 (a wide smile).
struct MoodFace: Shape {
    var bend: CGFloat

    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let x = rect.midX - side / 2, y = rect.midY - side / 2
        var path = Path()
        path.addEllipse(in: CGRect(x: x, y: y, width: side, height: side))
        for eye in [0.34, 0.66] {
            path.move(to: CGPoint(x: x + side * eye, y: y + side * 0.36))
            path.addLine(to: CGPoint(x: x + side * eye, y: y + side * 0.44))
        }
        let height = 0.66 - 0.05 * bend
        path.move(to: CGPoint(x: x + side * 0.3, y: y + side * height))
        path.addQuadCurve(to: CGPoint(x: x + side * 0.7, y: y + side * height), control: CGPoint(x: x + side * 0.5, y: y + side * (height + 0.24 * bend)))
        return path
    }
}

/// How energy, body and mood feel, right in the journal. The calm full page asks the same questions one after another.
struct JournalCheckInCard: View {
    let day: DayKey

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var checkIn: CheckIn { app.store.notes[day]?.checkIn ?? CheckIn() }

    var body: some View {
        HeraCard(padding: Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(day == DayKey(Date()) ? tr("How are you?", "Wie geht es dir?") : tr("How were you?", "Wie ging es dir?"))
                        .font(.headline)
                        .foregroundStyle(Palette.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.small)
                    Button(tr("Check-in", "Check-in")) { app.open(.checkIn) }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                        .accessibilityHint(tr("Asks the three questions one after another", "Stellt die drei Fragen nacheinander"))
                }
                ForEach(CheckIn.Item.allCases) { item in row(item) }
            }
        }
        .sensoryFeedback(.selection, trigger: checkIn)
    }

    private func row(_ item: CheckIn.Item) -> some View {
        let chosen = checkIn[item]
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(chosen.map { item.word($0) } ?? "–").font(.caption).foregroundStyle(Palette.label).contentTransition(.opacity)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(Array(CheckIn.scale), id: \.self) { step in button(item, step, isSelected: chosen == step) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.question)
    }

    private func button(_ item: CheckIn.Item, _ step: Int, isSelected: Bool) -> some View {
        Button {
            withAnimation(.snappy) { app.store.setCheckIn(item, isSelected ? nil : step, on: day) }
        } label: {
            CheckInSymbol(item: item, step: step)
                .foregroundStyle(isSelected ? Palette.card : Palette.label)
                .frame(width: 40, height: 36)
                .background(isSelected ? item.tint : .clear, in: .rect(cornerRadius: Space.medium, style: .continuous))
                .frame(width: 45, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("\(step) of 5, \(item.word(step))", "\(step) von 5, \(item.word(step))"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
