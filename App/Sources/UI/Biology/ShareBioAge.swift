import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import HeraCore

/// The Biological Age as a picture for others: dial, number, range and one sentence. No lab values, nothing about the reasons.
struct BioAgePicture: Transferable, Identifiable, Sendable {
    let id: String
    let number: String
    let delta: Double?
    let halfWidth: Double?
    let comparison: String?
    let range: String?
    let day: String

    /// nil without a number, and while a very high blood pressure comes first.
    init?(_ result: BioAgeResult) {
        guard !result.isUrgent, let number = BioTexts.headline(result) else { return nil }
        id = result.id
        self.number = number
        delta = result.delta
        halfWidth = result.halfWidth80
        comparison = BioTexts.ownComparison(result)
        range = BioTexts.range(result)
        day = HeraFormat.day(result.computedOn, withYear: true)
    }

    static var title: String { tr("My Biological Age", "Mein biologisches Alter") }

    /// Everything that stands on the picture, for people who listen to it.
    var spoken: String { ["\(Self.title): \(number)", comparison, range, note].compactMap { $0 }.joined(separator: ". ") }

    var note: String { tr("An estimate as of \(day)", "Eine Schätzung vom \(day)") }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
            .suggestedFileName("Hera.png")
    }

    @MainActor private func png() throws -> Data { try SharedPicture.png(of: BioAgePictureView(picture: self)) }
}

/// Fixed sizes on purpose: this is a picture and not a page.
private struct BioAgePictureView: View {
    let picture: BioAgePicture

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                HeartShape()
                    .fill(LinearGradient(colors: [ScoreKind.sleep.gradient[0], Palette.accent, ScoreKind.strain.gradient[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 30, height: 28)
                Text(BioAgePicture.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
            }
            dial
            words
        }
        .padding(28)
        .frame(width: 390)
        .background(Palette.card)
    }

    private var dial: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .top) {
                BioAgeDial(delta: picture.delta, halfWidth: picture.halfWidth).padding(.top, 52)
                VStack(spacing: -4) {
                    Text(picture.number).font(.system(size: 78, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
                    Text(tr("years", "Jahre")).font(.system(size: 15)).foregroundStyle(Palette.label)
                }
            }
            HStack(spacing: 8) {
                Label(tr("younger", "jünger"), systemImage: "arrow.left").foregroundStyle(Palette.better)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(tr("older", "älter"))
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(Palette.worse)
            }
            .overlay { Text(tr("my age", "mein Alter")).foregroundStyle(Palette.body) }
            .font(.system(size: 12, weight: .medium))
        }
        .frame(width: 330)
    }

    private var words: some View {
        VStack(spacing: 6) {
            if let comparison = picture.comparison {
                Text(comparison).font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.7)
            }
            if let range = picture.range {
                Text(range).font(.system(size: 15)).foregroundStyle(Palette.body)
            }
            Text(picture.note).font(.system(size: 12)).foregroundStyle(Palette.label).padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shows the finished picture first. Only the button below it opens the system's share sheet.
struct ShareBioAgeSheet: View {
    let picture: BioAgePicture

    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var hasFailed = false

    var body: some View {
        NavigationStack {
            HeraPage(spacing: Space.large) {
                preview.padding(.top, Space.medium)
                if let image {
                    Text(tr("Only what you see here is shared.", "Geteilt wird nur, was du hier siehst."))
                        .font(.footnote)
                        .foregroundStyle(Palette.label)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    share(image)
                }
            }
            .navigationTitle(tr("Share", "Teilen"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        .onAppear {
            image = SharedPicture.image(of: BioAgePictureView(picture: picture))
            hasFailed = image == nil
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 560, idealHeight: 640)
        #endif
    }

    @ViewBuilder private var preview: some View {
        if let image {
            Image(decorative: image, scale: SharedPicture.scale)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 390)
                .clipShape(.rect(cornerRadius: Space.corner, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Space.corner, style: .continuous).strokeBorder(Palette.hairline) }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(picture.spoken)
        } else if hasFailed {
            Text(tr("The picture could not be made. Close this page and try again.",
                    "Das Bild ließ sich nicht erstellen. Schließ diese Seite und versuch es noch einmal."))
                .font(.subheadline)
                .foregroundStyle(Palette.body)
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 300)
        }
    }

    private func share(_ image: CGImage) -> some View {
        ShareLink(item: picture, preview: SharePreview(BioAgePicture.title, image: Image(decorative: image, scale: SharedPicture.scale))) {
            Label(tr("Share the picture", "Bild teilen"), systemImage: "square.and.arrow.up")
                .font(.headline)
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, Space.large)
                .frame(minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(Palette.accent)
        .frame(maxWidth: .infinity)
    }
}
