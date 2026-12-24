import SwiftUI
import HeraCore

/// Asks for Apple Health on the watch, in Hera's words first. There is no "not now": who doesn't want it goes back.
struct NightPage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var night = NightWatch.shared
    @State private var isAsking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(tr("May I read Apple Health on the watch too? Then I work out your night right here, even while your iPhone is still locked.",
                        "Darf ich Apple Health auch auf der Uhr lesen? Dann rechne ich deine Nacht gleich hier aus, auch wenn dein iPhone noch gesperrt ist."))
                    .font(.footnote).foregroundStyle(Palette.body)
                Button {
                    isAsking = true
                    Task {
                        await night.allow()
                        isAsking = false
                    }
                } label: {
                    Text(tr("Allow", "Erlauben")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Palette.onAccent)
                .disabled(isAsking)
            }
            .besidePageDots()
        }
        .watchTitle(tr("Night", "Nacht"))
        // Back to the scores as soon as it is answered; the night follows by itself.
        .onChange(of: night.access) { dismiss() }
    }
}

/// The quiet way there, at the end of the scores. Gone once it was asked.
struct NightRow: View {
    var body: some View {
        if NightWatch.shared.access == .notAsked {
            NavigationLink { NightPage() } label: {
                Label { Text(tr("There when you wake up", "Beim Aufwachen schon da")).foregroundStyle(Palette.text) } icon: {
                    Image(systemName: "moon.zzz.fill").foregroundStyle(ScoreKind.sleep.ink)
                }
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, Space.medium)
                .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}
