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
                    Text(step.instructions)
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                        .fixedSize(horizontal: false, vertical: true)
                    buttons(progress)
                }
            }
            .padding(Space.medium)
            .frame(maxWidth: 560)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
            .padding(.horizontal, Space.medium)
            .padding(.vertical, 6)
            .sensoryFeedback(.success, trigger: progress.isMet) { _, new in new }
            .animation(reduceMotion ? nil : .snappy, value: progress.index)
        }
    }

    private func header(_ progress: TourProgress<HeraTourSnapshot>, _ step: TourStep<HeraTourSnapshot>) -> some View {
        HStack(spacing: Space.medium) {
            BuddyFigure(mood: progress.isMet ? .celebrating : .explaining, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(progress.isMet ? tr("Nice, that's it", "Super, genau so") : step.title).font(.headline).foregroundStyle(Palette.text)
                Text(tr("Step \(progress.index + 1) of \(progress.steps.count)", "Schritt \(progress.index + 1) von \(progress.steps.count)"))
                    .font(.caption)
                    .foregroundStyle(Palette.label)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) { icons }
        }
    }

    @ViewBuilder private var icons: some View {
        icon(isFolded ? "chevron.down" : "chevron.up", isFolded ? tr("Show the task", "Aufgabe zeigen") : tr("Hide the task", "Aufgabe ausblenden")) {
            withAnimation(.snappy) { isFolded.toggle() }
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
        HStack(spacing: Space.medium) {
            ProgressView(value: Double(progress.index + 1), total: Double(max(progress.steps.count, 1))).tint(Palette.accent)
                .accessibilityHidden(true)
            if !progress.isFirst {
                Button(tr("Back", "Zurück")) { goBack() }.buttonStyle(.borderless).tint(Palette.body)
            }
            if progress.primaryIsProminent {
                Button { advance() } label: { Text(title(progress)).fontWeight(.semibold).foregroundStyle(Palette.onAccent) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Palette.accent)
            } else {
                // Skipping is fine, but doing the step is the main path.
                Button(title(progress)) { advance() }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
            }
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
        withAnimation(.snappy) { progress = current }
        let index = current.index
        // A moment for "Super, genau so", then on by itself.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if progress?.index == index, progress?.isMet == true { advance() }
        }
    }

    private func advance() {
        guard var current = progress else { return }
        if current.next(at: latest ?? snapshot) { withAnimation(.snappy) { progress = current } } else { onClose() }
    }

    private func goBack() {
        guard var current = progress else { return }
        current.back(at: latest ?? snapshot)
        withAnimation(.snappy) { progress = current }
    }
}
