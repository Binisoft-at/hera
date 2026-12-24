import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import HeraCore

/// The Biological Age as a picture for others: ring, number, range and one sentence. No lab values, no own age, nothing about the reasons.
struct BioAgePicture: Transferable, Identifiable, Sendable {
    let id: String
    let ring: AgeRing?
    let number: Int
    let comparison: String?
    let range: String?
    let day: String
    /// Everything that stands on the picture, for people who listen to it.
    let spoken: String

    /// nil without a number, and while a very high blood pressure comes first.
    init?(_ result: BioAgeResult) {
        guard !result.isUrgent, let number = result.rounded else { return nil }
        id = result.id
        ring = AgeRing(result)
        self.number = number
        comparison = BioTexts.ownComparison(result)
        range = BioTexts.shortRange(result)
        day = HeraFormat.day(result.computedOn, withYear: true)
        spoken = ["\(Self.title): \(BioTexts.headline(result) ?? "\(number)")", comparison, BioTexts.range(result), Self.note(day)]
            .compactMap { $0 }.joined(separator: ". ")
    }

    static var title: String { tr("My Biological Age", "Mein biologisches Alter") }

    static func note(_ day: String) -> String { tr("an estimate as of \(day)", "Schätzung vom \(day)") }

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
        VStack(spacing: 18) {
            Text(BioAgePicture.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
            AgeRingView(ring: picture.ring, number: picture.number, ownAge: tr("my age", "mein Alter"), size: .picture)
            VStack(spacing: 6) {
                if let comparison = picture.comparison {
                    Text(comparison).font(.system(size: 19, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.7)
                }
                if let range = picture.range {
                    Text(tr("likely \(range)", "wahrscheinlich \(range)")).font(.system(size: 15)).foregroundStyle(Palette.body)
                }
            }
            HStack(spacing: 6) {
                HeartShape().fill(Palette.brand).frame(width: 16, height: 15)
                Text("Hera · " + BioAgePicture.note(picture.day)).font(.system(size: 12)).foregroundStyle(Palette.label)
            }
        }
        .padding(28)
        .frame(width: 390)
        .frame(minHeight: 488)
        .background { background }
    }

    /// A breath of the direction. Close to the own age there is none.
    @ViewBuilder private var background: some View {
        if let ring = picture.ring, abs(ring.value) >= 0.5 {
            let colour = YearsText.fill(ring.value)
            Palette.card.overlay { LinearGradient(colors: [colour.opacity(0), colour.opacity(0.12)], startPoint: .top, endPoint: .bottom) }
        } else {
            Palette.raised
        }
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
            .sheetTitleColour()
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
        .sheetEdgeColour()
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
                .padding(.horizontal, Space.large)
                .frame(minHeight: 36)
        }
        .buttonStyle(.heraMain)
        .frame(maxWidth: .infinity)
    }
}
