import SwiftUI
import CoreTransferable
import ImageIO
import UniformTypeIdentifiers
import HeraCore

/// Shares the day as a picture: date, the three rings and their words. Drawn only when it is really shared.
struct ShareDayButton: View {
    let record: DayRecord

    var body: some View {
        ShareLink(item: DayPicture(record: record), preview: SharePreview(HomeDate.title(record.day))) {
            Label(tr("Share the day", "Tag teilen"), systemImage: "square.and.arrow.up")
        }
    }
}

struct DayPicture: Transferable, Sendable {
    struct Part: Sendable, Identifiable {
        let kind: ScoreKind
        let value: Double?
        let text: String
        let word: String
        var id: ScoreKind { kind }
    }

    enum Failure: Error { case noImage }

    let title: String
    let parts: [Part]

    init(record: DayRecord) {
        title = HeraFormat.day(record.day, withYear: true)
        let kinds: [ScoreKind] = [.strain, .recovery, .sleep]
        parts = kinds.map { kind in
            let card = record.card(kind)
            return Part(kind: kind, value: card.result.value, text: card.valueText, word: card.word)
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
            .suggestedFileName("Hera.png")
    }

    @MainActor private func png() throws -> Data {
        let renderer = ImageRenderer(content: DayPictureView(picture: self))
        renderer.scale = 3
        guard let image = renderer.cgImage else { throw Failure.noImage }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { throw Failure.noImage }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw Failure.noImage }
        return data as Data
    }
}

private struct DayPictureView: View {
    let picture: DayPicture

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 6) {
                HeartShape()
                    .fill(LinearGradient(colors: [ScoreKind.sleep.gradient[0], Palette.accent, ScoreKind.strain.gradient[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 30, height: 28)
                Text(picture.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.text)
            }
            HStack(alignment: .top, spacing: 18) {
                ForEach(picture.parts) { part in column(part) }
            }
        }
        .padding(28)
        .frame(width: 390)
        .background(Palette.card)
    }

    private func column(_ part: DayPicture.Part) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().inset(by: 5).stroke(Palette.track, lineWidth: 10)
                if let value = part.value {
                    Circle()
                        .inset(by: 5)
                        .trim(from: 0, to: max(0.004, min(1, value / 100)))
                        .stroke(part.kind.ringGradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(part.text).font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
            }
            .frame(width: 96, height: 96)
            Text(part.kind.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
            Text(part.word).font(.system(size: 13)).foregroundStyle(part.kind.ink).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}
