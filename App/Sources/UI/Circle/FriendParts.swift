import SwiftUI
import BinisoftKit
import HeraCore

extension AppModel {
    /// The file for one person, ready for the share sheet. nil after saying why there is none.
    func circleFile(for id: UUID, isGoodbye: Bool = false) -> CircleCenter.Outgoing? {
        do { return try circle.outgoing(for: id, isGoodbye: isGoodbye) } catch { showCircleProblem(error) }
        return nil
    }

    func showCircleProblem(_ error: any Error) {
        toasts.show(((error as? CircleNotice)?.text ?? CircleTexts.notSaved).text, symbol: "info.circle.fill")
    }

    func circleFileWasSent(_ outgoing: CircleCenter.Outgoing) {
        circle.wasSent(outgoing)
        toasts.show(tr("Sent", "Geschickt"), symbol: "paperplane.fill")
    }
}

extension CircleCard {
    /// Everything that goes from 0 to 100, in the order somebody asks about it.
    private static let scores: [MetricID] = [.healthScore, .sleepScore, .recovery, .strain, .energy, .stress, .nutrition, .bodyScore, .mindScore, .soulScore]

    struct Score: Identifiable {
        let metric: MetricID
        let value: Double
        var id: MetricID { metric }
        var spoken: String { "\(metric.title) \(metric.text(value))" }
    }

    /// The scores of the day the card is about.
    var rings: [Score] {
        guard let day else { return [] }
        return Self.scores.compactMap { metric in self[metric][day].map { Score(metric: metric, value: $0) } }
    }

    /// From an earlier day than today, so the rings aren't how somebody is doing now.
    var isFromBefore: Bool { day.map { $0 < DayKey(Date()) } ?? false }
}

/// A score as a ring with its number. Paler when it is from an earlier day; the time beside it says so in words.
struct CircleRing: View {
    let score: CircleCard.Score
    let size: CGFloat
    var isPale = false

    private var lineWidth: CGFloat { max(4, size * 0.11) }

    var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(Palette.track, lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: max(0.004, min(1, score.value / 100)))
                .stroke(LinearGradient(colors: score.metric.gradient, startPoint: .bottomLeading, endPoint: .topTrailing), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(isPale ? 0.45 : 1)
            Text(HeraFormat.number(score.value))
                .font(.system(size: size * 0.33, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isPale ? Palette.label : Palette.text)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.spoken)
    }
}

/// One person in a list: name, how old their numbers are, and up to three rings. Opens their page.
struct FriendRow: View {
    let friend: CircleCenter.Friend

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { app.open(.friend(friend.id)) } label: {
            HStack(spacing: Space.medium) {
                ProfilePhoto(name: friend.link.shownName, photo: nil, size: 44).accessibilityHidden(true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Space.small) {
                        words
                        rings
                    }
                    Spacer(minLength: 0)
                } else {
                    words
                    Spacer(minLength: Space.small)
                    rings
                }
                OpensPage()
            }
            .frame(minHeight: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    private var status: String { CircleTexts.status(friend.link.step(at: Date()), friend.card, name: friend.link.shownName, now: Date()) }
    private var shown: ArraySlice<CircleCard.Score> { (friend.card?.rings ?? []).prefix(3) }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(friend.link.shownName).font(.headline).foregroundStyle(Palette.text)
                if friend.link.isPaused { Image(systemName: "pause.circle").font(.footnote).foregroundStyle(Palette.label) }
            }
            Text(status).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }

    private var rings: some View {
        HStack(spacing: Space.small) {
            ForEach(shown) { CircleRing(score: $0, size: 40, isPale: friend.card?.isFromBefore == true) }
        }
    }

    private var spoken: String {
        let pause = friend.link.isPaused ? tr("You're taking a break", "Du machst Pause") : nil
        return ([friend.link.shownName, status] + shown.map(\.spoken) + [pause].compactMap { $0 }).joined(separator: ", ")
    }
}

/// People in one card, with lines between them.
struct FriendList: View {
    let friends: [CircleCenter.Friend]

    var body: some View {
        RowCard {
            VStack(spacing: 0) {
                ForEach(friends) { friend in
                    if friend.id != friends.first?.id { Hairline().padding(.leading, 56) }
                    FriendRow(friend: friend)
                }
            }
        }
    }
}

/// A sentence with a small symbol in front, for what stands below the cards.
struct CircleFootnote: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The main button of a sheet, below everything that scrolls.
struct CircleBottomButton: View {
    let title: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(HeraButtonStyle(isMain: true, isWide: true))
            .controlSize(.large)
            .frame(maxWidth: 420)
            .disabled(!isEnabled)
            .padding(.horizontal, Space.page)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: .infinity)
    }
}
