#if os(iOS)
import SwiftUI
import UIKit
import BinisoftKit
import HeraCore

/// Drawing on a picture with a finger. The system's viewer has a pencil too, but it fills the screen with the picture of the page and hides its
/// own buttons, so nobody could tell it from the page itself. Here the picture lies in a frame and the first touch draws.
struct PictureMarking: View {
    /// Points as shares of the picture, so one line fits the screen and the file.
    typealias Line = [CGPoint]

    let file: URL
    let changed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picture: CGImage?
    @State private var lines: [Line] = []
    @State private var line: Line = []
    @State private var isRefused = false

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.background.ignoresSafeArea()
                if let picture { page(picture) }
            }
            .navigationTitle(tr("Draw", "Zeichnen"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("Undo", "Widerrufen"), systemImage: "arrow.uturn.backward") { _ = lines.popLast() }.disabled(lines.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig"), systemImage: "checkmark", action: finish) }
            }
            .alert(tr("That didn't work. Try again.", "Das hat nicht geklappt. Versuch es noch einmal."), isPresented: $isRefused) {}
        }
        .task {
            picture = await Task.detached { [file] in TestPicture.thumbnail(file, longest: TestPicture.longest) }.value
            if picture == nil { dismiss() }
        }
    }

    private func page(_ picture: CGImage) -> some View {
        Image(decorative: picture, scale: 1)
            .resizable()
            .overlay {
                GeometryReader { room in
                    Canvas { context, size in
                        for ink in Ink.all {
                            for line in lines + [line] { context.stroke(Path(Self.path(line, in: size)), with: .color(Color(uiColor: ink.color)), style: ink.style(in: size)) }
                        }
                    }
                    .contentShape(.rect)
                    .gesture(drawing(in: room.size))
                }
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.control.opacity(0.5)) }
            .aspectRatio(CGFloat(picture.width) / CGFloat(max(1, picture.height)), contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel(tr("Picture to draw on", "Bild zum Zeichnen"))
            .accessibilityIdentifier("testnotes.drawing")
            .accessibilityDirectTouch()
            .padding(Space.page)
    }

    private func drawing(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                // A line the system interrupted stays, and the next one doesn't go on from its end.
                if touch.translation == .zero { finishLine() }
                line.append(CGPoint(x: touch.location.x / max(1, size.width), y: touch.location.y / max(1, size.height)))
            }
            .onEnded { _ in finishLine() }
    }

    private func finishLine() {
        if !line.isEmpty { lines.append(line) }
        line = []
    }

    private func finish() {
        finishLine()
        guard let picture, !lines.isEmpty else { return dismiss() }
        do {
            try Self.jpeg(lines, on: picture).write(to: file, options: .atomic)
            changed()
            dismiss()
        } catch {
            AppLog.error("A picture that was drawn on couldn't be saved: \(error.localizedDescription)", category: "notes")
            isRefused = true
        }
    }

    // MARK: The lines

    /// Red with a white edge, so it can be seen on every page. The colours don't follow light and dark, because they end up in the file.
    private struct Ink {
        let color: UIColor
        /// As a share of the longer side.
        let width: CGFloat

        static let all = [Ink(color: .white, width: 0.0095), Ink(color: UIColor(red: 0.90, green: 0.10, blue: 0.16, alpha: 1), width: 0.0055)]

        func width(in size: CGSize) -> CGFloat { width * max(size.width, size.height) }
        func style(in size: CGSize) -> StrokeStyle { StrokeStyle(lineWidth: width(in: size), lineCap: .round, lineJoin: .round) }
    }

    private static func path(_ line: Line, in size: CGSize) -> CGPath {
        let points = line.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }, path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        // A tap is a dot.
        path.addLine(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }

    private static func jpeg(_ lines: [Line], on picture: CGImage) -> Data {
        let size = CGSize(width: picture.width, height: picture.height), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            UIImage(cgImage: picture).draw(in: CGRect(origin: .zero, size: size))
            let page = context.cgContext
            page.setLineCap(.round)
            page.setLineJoin(.round)
            for ink in Ink.all {
                page.setStrokeColor(ink.color.cgColor)
                page.setLineWidth(ink.width(in: size))
                for line in lines {
                    page.addPath(path(line, in: size))
                    page.strokePath()
                }
            }
        }
    }
}
#endif
