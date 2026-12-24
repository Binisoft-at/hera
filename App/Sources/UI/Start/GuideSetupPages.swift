import SwiftUI
import HeraCore

/// How to get the most out of Hera: devices first, then the other apps.
struct GuideSetupPage: View {
    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(SetupGuide.intro)
            section(tr("Watch and iPhone", "Uhr und iPhone"), nil, SetupGuide.devices)
            if !SetupGuide.apps.isEmpty { section(tr("Binisoft apps", "Binisoft-Apps"), SetupGuide.appsNote, SetupGuide.apps) }
        }
        .navigationTitle(SetupGuide.title)
        .inlineNavigationTitle()
    }

    private func section(_ title: String, _ detail: String?, _ parts: [SetupSection]) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title, detail: detail)
            GuideList(rows: parts.map { GuideRow(.setupPart($0.id), symbol: $0.symbol, title: $0.title.text, preview: $0.gain.text) })
        }
    }
}

struct GuideSetupPartPage: View {
    let id: String
    @Environment(AppModel.self) private var app

    var body: some View {
        if let part = SetupGuide.sections.first(where: { $0.id == id }) {
            HeraPage(spacing: Space.section) {
                HeraCard {
                    HStack(alignment: .top, spacing: Space.medium) {
                        SymbolBadge(symbol: part.symbol, tint: Palette.info, size: 44)
                        GuideParagraph(title: tr("What you gain", "Was es dir bringt"), text: part.gain.text)
                    }
                }
                GuideTips(title: tr("Step by step", "Schritt für Schritt"), tips: part.steps, isNumbered: true)
            }
            .navigationTitle(part.title.text)
            .inlineNavigationTitle()
        } else {
            HeraPage {
                EmptyHint(hera: .uncertain, symbol: "sparkles", title: tr("This page is gone", "Diese Seite gibt es nicht mehr"),
                          message: tr("The guide shows everything that is there now.", "In der Anleitung steht alles, was es jetzt gibt."),
                          actionTitle: tr("Open the guide", "Anleitung öffnen")) { app.open(.guide) }
                    .padding(.top, Space.section)
            }
        }
    }
}

/// "What Hera reads and why". Shown before Apple's question and in the guide.
struct GuideReadingPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraPage(spacing: Space.section) {
            StartText(HealthReading.intro)
            GuideReadingGroups()
            GuideTips(title: tr("What Hera writes", "Was Hera schreibt"), detail: HealthReading.writesNothingElse, tips: HealthReading.writes, tint: ScoreKind.recovery.ink)
            GuideTips(title: tr("What Hera doesn't read", "Was Hera nicht liest"), tips: HealthReading.notRead, tint: Palette.label)
            GuideText(parts: [(tr("Changing it later", "Später ändern"), HealthReading.changeLater), (tr("If something stays empty", "Wenn etwas leer bleibt"), HealthReading.deniedLooksEmpty)])
            GuideSourcesCard(sources: HealthReading.sources)
        }
        .navigationTitle(HealthReading.title)
        .inlineNavigationTitle()
    }
}

/// Every kind of data with its reason. A tap shows the single items and what is missing without them.
struct GuideReadingGroups: View {
    @State private var open: Set<String> = []

    var body: some View {
        StartList(items: HealthReading.groups) { group in
            DisclosureGroup(isExpanded: isOpen(group.id)) {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Text(group.items.map(\.text).joined(separator: ", ")).font(.subheadline).foregroundStyle(Palette.body)
                    Label { Text(group.without.text) } icon: { Image(systemName: "minus.circle") }
                        .font(.footnote).foregroundStyle(Palette.label)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.small)
            } label: {
                StartRow(symbol: group.symbol, tint: ScoreKind.recovery.ink, title: group.title.text, detail: group.why.text, trailing: nil)
            }
            .disclosureGroupStyle(QuietDisclosureStyle())
        }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding { open.contains(id) } set: { isOpen in withAnimation(.snappy) { if isOpen { open.insert(id) } else { open.remove(id) } } }
    }
}
