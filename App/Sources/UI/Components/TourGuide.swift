import SwiftUI
import BinisoftKit
import HeraCore

/// Hera leads through the tour herself: a card with her face, one task at a time. It stands above the page and never covers what it
/// talks about. The steps, and when one counts as done, come from BinisoftKit; only the card is Hera's own.
struct TourGuide: ViewModifier {
    let steps: [TourStep<HeraTourSnapshot>]
    let snapshot: HeraTourSnapshot
    let startAt: String?
    let onClose: () -> Void

    @State private var progress: TourProgress<HeraTourSnapshot>?
    @State private var latest: HeraTourSnapshot?
    @State private var isFolded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// With the room around the label a finger gets 44 points. A pointer needs less.
    private static let labelHeight: CGFloat? = PlatformInfo.isMac ? nil : 30

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            card
            content
        }
        .background(Palette.background.ignoresSafeArea())
        .onAppear {
            if progress == nil { progress = TourProgress(steps: steps, start: snapshot, startAt: startAt) }
            latest = snapshot
        }
        .onChange(of: snapshot) { _, new in observe(new) }
    }

    @ViewBuilder private var card: some View {
        if let progress, let step = progress.step {
            VStack(alignment: .leading, spacing: Space.small) {
                header(progress, step)
                if !isFolded {
                    if typeSize.isAccessibilitySize {
                        // The page below has to stay usable, so the long words scroll instead of pushing it away.
                        ScrollView { instructions(step) }.frame(maxHeight: 180).scrollBounceBehavior(.basedOnSize)
                    } else {
                        instructions(step)
                    }
                    buttons(progress)
                }
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: 560)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .padding(.horizontal, Space.page)
            .padding(.vertical, Space.small)
            .sensoryFeedback(.success, trigger: progress.isMet) { _, new in new }
            .animation(reduceMotion ? nil : .snappy, value: progress.index)
        }
    }

    private func instructions(_ step: TourStep<HeraTourSnapshot>) -> some View {
        Text(step.instructions)
            .font(.subheadline)
            .foregroundStyle(Palette.body)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func header(_ progress: TourProgress<HeraTourSnapshot>, _ step: TourStep<HeraTourSnapshot>) -> some View {
        if typeSize.isAccessibilitySize {
            HStack(spacing: 0) {
                BuddyFigure(mood: mood(progress), size: 48)
                Spacer(minLength: 0)
                icons
            }
            words(progress, step)
        } else {
            HStack(spacing: Space.medium) {
                BuddyFigure(mood: mood(progress), size: 48)
                words(progress, step)
                Spacer(minLength: 0)
                HStack(spacing: 0) { icons }
            }
        }
    }

    private func words(_ progress: TourProgress<HeraTourSnapshot>, _ step: TourStep<HeraTourSnapshot>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(progress.isMet ? tr("That's it", "Genau so") : step.title).font(.headline).foregroundStyle(Palette.text)
            Text(tr("Step \(progress.index + 1) of \(progress.steps.count)", "Schritt \(progress.index + 1) von \(progress.steps.count)"))
                .font(.caption)
                .foregroundStyle(Palette.label)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func mood(_ progress: TourProgress<HeraTourSnapshot>) -> BuddyMood {
        if progress.isLast { return .celebrating }
        if progress.isMet { return .encouraging }
        return progress.isFirst ? .idle : .explaining
    }

    @ViewBuilder private var icons: some View {
        icon(isFolded ? "chevron.down" : "chevron.up", isFolded ? tr("Show the task", "Aufgabe zeigen") : tr("Hide the task", "Aufgabe ausblenden")) {
            withAnimation(reduceMotion ? nil : .snappy) { isFolded.toggle() }
        }
        icon("xmark", tr("End the tour", "Tour beenden"), action: onClose)
    }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func buttons(_ progress: TourProgress<HeraTourSnapshot>) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.medium) {
                bar(progress).frame(minWidth: 48, idealWidth: 48, maxWidth: .infinity)
                // The buttons take what their words need, the bar takes the rest. Otherwise "Überspringen" breaks in the middle.
                back(progress).layoutPriority(1)
                main(progress).layoutPriority(1)
            }
            VStack(spacing: Space.small) {
                bar(progress)
                HStack(spacing: Space.medium) {
                    back(progress).layoutPriority(1)
                    Spacer(minLength: 0)
                    main(progress).layoutPriority(1)
                }
            }
        }
    }

    private func bar(_ progress: TourProgress<HeraTourSnapshot>) -> some View {
        ProgressView(value: Double(progress.index + 1), total: Double(max(progress.steps.count, 1)))
            .tint(Palette.label)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func back(_ progress: TourProgress<HeraTourSnapshot>) -> some View {
        if !progress.isFirst {
            Button { goBack() } label: { Text(tr("Back", "Zurück")).font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(.rect) }
                .buttonStyle(.borderless).tint(Palette.body)
        }
    }

    @ViewBuilder private func main(_ progress: TourProgress<HeraTourSnapshot>) -> some View {
        if progress.primaryIsProminent {
            Button { advance() } label: { Text(title(progress)).fontWeight(.semibold).frame(minHeight: Self.labelHeight) }
                .buttonStyle(.heraMain)
        } else {
            // Skipping is fine, but doing the step is the main path.
            Button { advance() } label: { Text(title(progress)).frame(minHeight: Self.labelHeight) }
                .buttonStyle(.hera)
        }
    }

    private func title(_ progress: TourProgress<HeraTourSnapshot>) -> String {
        if progress.isLast { return tr("Done", "Fertig") }
        if let step = progress.step, step.goal.isManual { return progress.isFirst ? tr("Let's go", "Los geht's") : tr("Continue", "Weiter") }
        return progress.isMet ? tr("Next", "Weiter") : tr("Skip", "Überspringen")
    }

    private func observe(_ new: HeraTourSnapshot) {
        latest = new
        guard var current = progress, current.observe(new) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { progress = current }
        let index = current.index
        // A moment for "Genau so", then on by itself.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if progress?.index == index, progress?.isMet == true { advance() }
        }
    }

    private func advance() {
        guard var current = progress else { return }
        if current.next(at: latest ?? snapshot) { withAnimation(reduceMotion ? nil : .snappy) { progress = current } } else { onClose() }
    }

    private func goBack() {
        guard var current = progress else { return }
        current.back(at: latest ?? snapshot)
        withAnimation(reduceMotion ? nil : .snappy) { progress = current }
    }
}
