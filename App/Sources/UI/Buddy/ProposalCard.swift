import SwiftUI
import HeraCore

/// Something Claude would like to write into Hera. Nothing happens before the person says yes.
struct ProposalCard: View {
    let proposal: BuddyCenter.Proposal

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "square.and.pencil", tint: Palette.label)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Shall I add this?", "Soll ich das eintragen?")).font(.footnote).foregroundStyle(Palette.label)
                    Text(proposal.title).font(.headline).foregroundStyle(Palette.text)
                }
            }
            .accessibilityElement(children: .combine)
            lines
            buttons
        }
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        // Not one more answer: this one waits for the person.
        .overlay { RoundedRectangle(cornerRadius: Space.corner, style: .continuous).strokeBorder(Palette.control, lineWidth: 1) }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(proposal.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.medium) { choices }
            VStack(spacing: Space.small) { choices }
        }
        .controlSize(.large)
    }

    @ViewBuilder private var choices: some View {
        Button(tr("Don't add", "Nicht eintragen")) { app.buddy.answerProposal(false) }.buttonStyle(HeraButtonStyle(isWide: true))
        Button(tr("Add", "Eintragen")) { app.buddy.answerProposal(true) }.buttonStyle(HeraButtonStyle(isMain: true, isWide: true))
    }
}
