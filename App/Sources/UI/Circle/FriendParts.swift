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

extension CircleCenter {
    /// With a relay my yes goes out by itself, but it can take until there is internet. By hand or as a file the person does it, and the demo
    /// sends nothing.
    func isSendingAnswer(to friend: Friend) -> Bool {
        guard !isByHand, !isDemo, !needsConsent, sendsFromHere(friend.link), let answer = friend.link.answer else { return false }
        return answer.isHandedOver != true
    }
}

extension View {
    /// Asks the relay about this one person or invitation every ten seconds, for a page somebody waits in front of.
    func looks(for id: UUID, while isWaiting: Bool = true) -> some View { modifier(CircleLooking(id: id, isWaiting: isWaiting)) }
}

private struct CircleLooking: ViewModifier {
    let id: UUID
    let isWaiting: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        // A page can stay open on a Mac for days, so only while somebody can see it.
        let isLooking = isWaiting && scenePhase == .active
        content.task(id: isLooking) {
            while isLooking, !Task.isCancelled {
                // A yes that found no internet tries again, because the page says to leave Hera open.
                if app.circle.friend(id)?.link.answer != nil { await app.circle.send() }
                await app.circle.look(for: id)
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }
}

extension CircleCard {
    /// Everything that goes from 0 to 100, in the order somebody asks about it.
    private static let scores: [MetricID] = [.healthScore, .sleepScore, .recovery, .strain, .energy, .stress, .nutrition, .bodyScore, .mindScore, .soulScore]

    struct Score: Identifiable {
        let metric: MetricID
        let value: Double
        let day: DayKey
        var id: MetricID { metric }
        /// From an earlier day, so it isn't how somebody is doing now.
        var isFromBefore: Bool { day < DayKey(Date()) }
        var spoken: String {
            let text = "\(metric.title) \(metric.text(value))"
            return isFromBefore ? "\(text), \(HeraFormat.relativeDay(day, today: DayKey(Date())))" : text
        }
    }

    /// Right after midnight the new day has no scores yet, so the day before counts too.
    func newest(_ metrics: [MetricID]) -> [Score] {
        guard let day else { return [] }
        return metrics.compactMap { metric in self[metric].latest(on: day, within: 2).map { Score(metric: metric, value: $0.value, day: $0.day) } }
    }

    var rings: [Score] { newest(Self.scores) }
}

/// A score as a ring with its number. Paler when it is from an earlier day.
struct CircleRing: View {
    let score: CircleCard.Score
    let size: CGFloat

    private var isPale: Bool { score.isFromBefore }
    private var lineWidth: CGFloat { max(4, size * 0.11) }

    var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(Palette.track, lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: max(0.004, min(1, score.value / 100)))
                .stroke(ScoreKind.ringGradient(score.metric.gradient, filled: score.value / 100), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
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
                        if !shown.isEmpty { rings }
                    }
                    // The texts get all the width there is, and higher rows need room above and below.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Space.medium)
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

    private var status: String { CircleTexts.status(friend.link.step(at: Date()), friend.card, isSilent: friend.isSilent, name: friend.link.shownName, now: Date()) }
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
            ForEach(shown) { CircleRing(score: $0, size: 40) }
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
    /// Symbols are not equally wide, but texts below each other begin at the same edge.
    @ScaledMetric(relativeTo: .footnote) private var symbolWidth: CGFloat = 18

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: symbol).frame(minWidth: symbolWidth).accessibilityHidden(true)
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
