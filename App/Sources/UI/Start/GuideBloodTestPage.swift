import SwiftUI
import HeraCore

/// "Reading a blood test". The lab pages lead here.
struct GuideBloodTestPage: View {
    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(BloodTestGuide.intro)
            GuideText(parts: BloodTestGuide.parts.map { (title: $0.title.text, text: $0.text.text) })
            GuideTips(title: tr("Before the next blood test", "Vor der nächsten Abnahme"), tips: BloodTestGuide.before, tint: Palette.info)
            GuideSourcesCard(sources: BloodTestGuide.sources)
        }
        .navigationTitle(BloodTestGuide.title)
        .inlineNavigationTitle()
    }
}

/// The way there from a lab page.
struct BloodTestGuideLink: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.guideTopic(.bloodTest)) } label: {
            HStack(spacing: Space.small) {
                Image(systemName: "questionmark.circle").accessibilityHidden(true)
                Text(BloodTestGuide.title)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
