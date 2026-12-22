import SwiftUI
import HeraCore

/// Something Claude would like to write into Hera. Nothing happens before the person says yes.
struct ProposalCard: View {
    let proposal: BuddyCenter.Proposal

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "plus.circle.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Shall I add this?", "Soll ich das eintragen?")).font(.footnote).foregroundStyle(Palette.label)
                    Text(proposal.title).font(.headline).foregroundStyle(Palette.text)
                }
            }
            .accessibilityElement(children: .combine)
            lines
            if let problem = proposal.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.worse)
            }
            buttons
        }
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Space.corner, style: .continuous).strokeBorder(Palette.accent.opacity(0.45), lineWidth: 1) }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(proposal.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: Space.medium) {
            Button { app.buddy.answerProposal(false) } label: {
                Text(tr("No", "Nein")).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            if proposal.problem == nil {
                Button { app.buddy.answerProposal(true) } label: {
                    Text(tr("Add", "Hinzufügen")).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Palette.accent)
    }
}
