import SwiftUI
import BinisoftKit
import HeraCore

extension View {
    /// Short messages such as "Gruppe gesichert", with the way back. The kit decides how long one stays; this is how it looks in Hera.
    func shortMessages(_ center: ToastCenter, bottomPadding: CGFloat) -> some View { modifier(MessageOverlay(center: center, bottomPadding: bottomPadding)) }
}

private struct MessageOverlay: ViewModifier {
    let center: ToastCenter
    let bottomPadding: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = center.current {
                MessageBar(toast: toast) { center.performUndo() }
                    .padding(.horizontal, Space.page)
                    .padding(.bottom, bottomPadding)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.offset(y: Space.large).combined(with: .opacity))
                    .id(toast.id)
            }
        }
    }
}

private struct MessageBar: View {
    let toast: Toast
    let undo: () -> Void

    var body: some View {
        HStack(spacing: Space.medium) {
            Image(systemName: toast.symbol).foregroundStyle(Palette.label).accessibilityHidden(true)
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Space.medium)
            if toast.undo != nil {
                Spacer(minLength: Space.small)
                Button(action: undo) {
                    Text(tr("Undo", "Widerrufen"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                        .fixedSize()
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Space.large)
        .glassEffect(.regular, in: .rect(cornerRadius: Space.corner))
        .frame(maxWidth: 520)
    }
}
