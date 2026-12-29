#if os(iOS)
import SwiftUI
import UIKit
import BinisoftKit
import HeraCore

extension View {
    /// The button for test notes, above everything in this window: pages, sheets and the tour.
    func testNotesButton(_ app: AppModel) -> some View {
        background {
            if TestNoteShelf.isShown(app.launch) { NotesWindowHost(app: app).accessibilityHidden(true) }
        }
    }
}

/// Gives the scene a second window that lies on top. An overlay in SwiftUI would end below every sheet.
private struct NotesWindowHost: UIViewRepresentable {
    let app: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(app: app) }

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        anchor.onWindow = { [weak coordinator = context.coordinator] in coordinator?.attach(to: $0) }
        return anchor
    }

    func updateUIView(_ anchor: Anchor, context: Context) {}

    static func dismantleUIView(_ anchor: Anchor, coordinator: Coordinator) { coordinator.detach() }

    final class Anchor: UIView {
        var onWindow: (UIWindow) -> Void = { _ in }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { onWindow(window) }
        }
    }

    @MainActor
    final class Coordinator {
        private let desk: NotesDesk
        private var window: NotesWindow?

        init(app: AppModel) { desk = NotesDesk(app: app) }

        func attach(to main: UIWindow) {
            guard window == nil, let scene = main.windowScene else { return }
            let window = NotesWindow(windowScene: scene)
            window.desk = desk
            window.windowLevel = .normal + 1
            let host = UIHostingController(rootView: NotesLayer().environment(desk.app).environment(desk))
            host.view.backgroundColor = .clear
            window.rootViewController = host
            window.isHidden = false
            self.window = window
            desk.takePicture = { [weak main] in main?.pictureForNote() }
            desk.screen = { [weak main] in main?.factsForNote ?? [] }
            // The keyboard writes into the window that is "key".
            desk.onOpen = { [weak window] in window?.makeKey() }
            // Not at once. After a swipe SwiftUI is still in the middle of closing the sheet here, and the keyboard that goes away with the
            // old window makes it start over: that ends Hera.
            desk.onClose = { [weak main, weak desk] in
                Task { if desk?.isOpen == false { main?.makeKey() } }
            }
            openDemo()
        }

        func detach() {
            window?.isHidden = true
            window?.rootViewController = nil
            window = nil
        }

        private func openDemo() {
            guard let screen = TestNoteShelf.demoScreen(desk.app.launch) else { return }
            Task { [desk] in
                // Until the page below has its numbers.
                try? await Task.sleep(for: .seconds(3))
                desk.openDemo(screen)
            }
        }
    }
}

private final class NotesWindow: UIWindow {
    weak var desk: NotesDesk?

    private var isBusy: Bool { desk?.isOpen == true || rootViewController?.presentedViewController != nil }

    /// Every touch beside the button goes to the app below.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        isBusy ? super.point(inside: point, with: event) : desk?.spot.insetBy(dx: -4, dy: -4).contains(point) == true
    }

    /// Otherwise a touch on the button would close the keyboard below.
    override var canBecomeKey: Bool { isBusy }
}

private extension UIWindow {
    /// The page with its sheets, as it is now. The button isn't on it, because it has a window of its own.
    func pictureForNote() -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(traitCollection.displayScale, TestPicture.longest / max(bounds.width, bounds.height, 1))
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(bounds: bounds, format: format).jpegData(withCompressionQuality: 0.85) { _ in drawHierarchy(in: bounds, afterScreenUpdates: false) }
    }

    /// What decides how a page looks and isn't the same for everybody.
    var factsForNote: [String] {
        var facts = ["\(Int(bounds.width))×\(Int(bounds.height))", traitCollection.userInterfaceStyle == .dark ? "dark" : "light"]
        let size = traitCollection.preferredContentSizeCategory
        if size != .large { facts.append("text " + size.rawValue.replacingOccurrences(of: "UICTContentSizeCategory", with: "")) }
        if UIAccessibility.isReduceMotionEnabled { facts.append("reduce motion") }
        if UIAccessibility.isVoiceOverRunning { facts.append("VoiceOver") }
        return facts
    }
}

// MARK: - The button

/// All that lies in the window: the button, and the notes as a sheet above it.
private struct NotesLayer: View {
    @Environment(NotesDesk.self) private var desk
    @AppStorage(TestNoteShelf.buttonKey) private var showsButton = true

    var body: some View {
        @Bindable var desk = desk
        ZStack {
            if showsButton { NotesButton() } else { Color.clear }
        }
        .onChange(of: showsButton) { if !showsButton { desk.spot = .zero } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in if showsButton { desk.screenshotTaken() } }
        .sheet(isPresented: $desk.isOpen, onDismiss: desk.closed) {
            NotesSheet().environment(desk.app).environment(desk).environment(\.buddyPresence, desk.app.buddy.presence).tint(Palette.accent).appearanceFromSettings()
        }
        .tint(Palette.accent)
        .appearanceFromSettings()
    }
}

/// Small and round at the edge. It can be moved out of the way and stays where it was put.
private struct NotesButton: View {
    @Environment(NotesDesk.self) private var desk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hera.testNotes.isLeft") private var isLeft = false
    /// From the top, as a share of the room there is.
    @AppStorage("hera.testNotes.height") private var height = 0.7
    @State private var drag = CGSize.zero

    private static let size: CGFloat = 46

    var body: some View {
        GeometryReader { room in
            face
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { desk.spot = $0 }
                .onTapGesture { desk.write() }
                .onLongPressGesture { desk.showList() }
                .gesture(move(in: room))
                .offset(drag)
                .padding(.top, max(0, (room.size.height - Self.size) * min(1, max(0, height))))
                .padding(.horizontal, Space.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeft ? .topLeading : .topTrailing)
        }
        .animation(reduceMotion ? nil : .snappy, value: desk.hasOffer)
        .sensoryFeedback(.selection, trigger: desk.isOpen) { _, isOpen in isOpen }
    }

    private var face: some View {
        HStack(spacing: Space.small) {
            Image(systemName: "note.text.badge.plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.accent)
            if desk.hasOffer { Text(tr("Note on it?", "Notiz dazu?")).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).fixedSize() }
        }
        .padding(.horizontal, desk.hasOffer ? Space.large : 0)
        .frame(minWidth: Self.size, minHeight: Self.size)
        .contentShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("New test note", "Neue Testnotiz"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { desk.write() }
        .accessibilityAction(named: tr("All test notes", "Alle Testnotizen")) { desk.showList() }
        .accessibilityIdentifier("testnotes.button")
    }

    private func move(in room: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { drag = $0.translation }
            .onEnded { end in
                let area = room.frame(in: .global), free = max(1, area.height - Self.size)
                withAnimation(reduceMotion ? nil : .snappy) {
                    isLeft = end.predictedEndLocation.x < area.midX
                    height = min(1, max(0, height + end.translation.height / free))
                    drag = .zero
                }
            }
    }
}
#endif
