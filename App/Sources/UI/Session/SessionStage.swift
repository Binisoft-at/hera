import Accessibility
import SwiftUI
import HeraCore

/// The running session: one thing to look at, a few words, and what comes next.
struct SessionStage: View {
    let model: SessionModel
    @State private var isEnding = false
    @State private var showsSound = false
    @State private var showsSteps = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Space.large) {
                    header
                    Spacer(minLength: Space.small)
                    step(in: proxy.size)
                        .id(model.stepChanges)
                        .transition(change)
                    Spacer(minLength: Space.small)
                    SessionNextUp(model: model) { showsSteps = true }
                }
                .padding(.horizontal, Space.page)
                .padding(.vertical, Space.medium)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                .animation(.smooth(duration: Motion.gesture), value: model.stepChanges)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SessionControls(model: model) }
        .background { SessionBackdrop(score: model.item.score(of: model.step)).animation(.smooth(duration: Motion.celebration), value: model.stepChanges) }
        .toolbar { ToolbarItem(placement: .primaryAction) { menu } }
        .sheet(isPresented: $showsSound) { SessionSoundPanel(model: model) }
        .sheet(isPresented: $showsSteps) { SessionStepList(model: model) }
        .confirmationDialog(tr("End the session?", "Einheit beenden?"), isPresented: $isEnding, titleVisibility: .visible) {
            Button(tr("End and save", "Beenden und sichern")) { model.end() }
            Button(tr("Go on", "Weitermachen"), role: .cancel) {}
        } message: {
            Text(tr("What you have done so far counts. To go on later, just close the page.", "Was du bis jetzt geschafft hast, zählt. Willst du später weitermachen, schließ einfach die Seite."))
        }
        .onChange(of: model.stepChanges) { _, _ in announce() }
    }

    private var change: AnyTransition {
        reduceMotion ? AnyTransition.opacity : AnyTransition.asymmetric(insertion: AnyTransition.opacity.combined(with: .offset(y: 18)), removal: .opacity)
    }

    private var menu: some View {
        Menu {
            Button(tr("Voice and sound", "Stimme und Klang"), systemImage: "speaker.wave.2") { showsSound = true }
            Button(tr("All steps", "Alle Schritte"), systemImage: "list.bullet") { showsSteps = true }
            Divider()
            Button(tr("End session", "Einheit beenden"), systemImage: "flag.checkered") { isEnding = true }
        } label: {
            Label(tr("More", "Mehr"), systemImage: "ellipsis")
        }
    }

    private var header: some View {
        VStack(spacing: Space.small) {
            SessionBars(model: model)
            HStack {
                ShortText(place)
                Spacer(minLength: Space.medium)
                ShortText(SessionDisplay.timeLeft(model.run.remainingInSession(model.now)))
            }
            .font(.footnote)
            .foregroundStyle(Palette.label)
        }
    }

    private var place: String {
        let count = tr("Step \(model.run.index + 1)/\(model.run.steps.count)", "Schritt \(model.run.index + 1)/\(model.run.steps.count)")
        guard let step = model.step, let round = model.item.roundText(step) else { return count }
        return round
    }

    @ViewBuilder private func step(in size: CGSize) -> some View {
        if let step = model.step {
            VStack(spacing: Space.large) {
                figure(step, size: min(size.width - 2 * Space.section, size.height * 0.46, 330))
                SessionWords(model: model, step: step)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func figure(_ step: RunStep, size: CGFloat) -> some View {
        let size = max(150, size)
        switch step.step.kind {
        case .breathe: SessionBreath(model: model, size: size)
        case .timer, .rest, .audio:
            if model.isBreathingInside { SessionBreath(model: model, size: size) } else if step.waitsForTap { emblem(step) } else { SessionRing(model: model, size: size) }
        case .count: SessionCounter(model: model)
        case .measure:
            if let metric = step.step.metric { SessionMeasure(model: model, metric: metric) } else { emblem(step) }
        case .question: SessionQuestion(model: model)
        case .instruction, .check: emblem(step)
        }
    }

    private func emblem(_ step: RunStep) -> some View {
        let score = model.item.score(of: step)
        return Image(systemName: step.symbol)
            .font(.system(size: 52, weight: .light))
            .foregroundStyle(score.ink)
            .frame(width: 128, height: 128)
            .background(score.gradient[0].opacity(0.2), in: .circle)
            .accessibilityHidden(true)
    }

    /// Someone who doesn't look at the screen hears where the session is, unless Hera already speaks.
    private func announce() {
        guard model.page == .running, let step = model.step, model.caption == nil else { return }
        let words = [step.headline, model.item.roundText(step).map(HeraFormat.spoken), step.amountText].compactMap { $0 }.joined(separator: ", ")
        AccessibilityNotification.Announcement(words).post()
    }
}

/// Title and text of the step. While Hera speaks, her sentence is there to read along.
private struct SessionWords: View {
    let model: SessionModel
    let step: RunStep

    var body: some View {
        VStack(spacing: Space.small) {
            Text(step.headline)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            if !step.step.text.isEmpty { Text(step.step.text).font(.body).foregroundStyle(Palette.body) }
            if let caption = model.caption, caption != step.step.text {
                Text(caption)
                    .font(.title3)
                    .foregroundStyle(model.item.score(of: step).ink)
                    .id(caption)
                    .transition(.opacity)
                    .padding(.top, Space.small)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.smooth(duration: Motion.standard), value: model.caption)
    }
}

/// What comes after this step.
private struct SessionNextUp: View {
    let model: SessionModel
    let showAll: () -> Void

    var body: some View {
        Button(action: showAll) {
            HStack(spacing: Space.medium) {
                Image(systemName: model.run.following?.symbol ?? "flag.checkered").foregroundStyle(Palette.label).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.run.following == nil ? tr("Last step", "Letzter Schritt") : tr("Next", "Danach")).font(.caption).foregroundStyle(Palette.label)
                    Text(model.run.following?.headline ?? tr("Then you're done", "Dann hast du es geschafft")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).lineLimit(2)
                }
                Spacer(minLength: Space.small)
                if let amount = model.run.following?.amountText { Text(amount).font(.subheadline).foregroundStyle(Palette.label).multilineTextAlignment(.trailing) }
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Shows all steps", "Zeigt alle Schritte"))
    }
}
