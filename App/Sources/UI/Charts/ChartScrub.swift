import SwiftUI
import Charts

extension View {
    /// Reads a chart: hold a finger on it and move, or point at it with the mouse. nil when the finger is gone. Scrolling and the back swipe
    /// stay free, because nothing happens before the finger has rested a moment.
    func chartScrub(_ read: @escaping (CGFloat?) -> Void) -> some View {
        contentShape(.rect)
            #if os(iOS)
            .gesture(ScrubGesture(read: read))
            #endif
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): read(point.x)
                case .ended: read(nil)
                }
            }
    }

    /// The same for a chart of Swift Charts, with the moment under the finger.
    func chartReading(_ touch: Binding<ChartTouch?>) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    Color.clear
                        .chartScrub { x in
                            touch.wrappedValue = x.flatMap { x in
                                proxy.value(atX: min(max(0, x - plot.minX), plot.width), as: Date.self).map { ChartTouch(x: x, date: $0) }
                            }
                        }
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Where the finger is, in the chart and in time.
struct ChartTouch: Equatable {
    var x: CGFloat
    var date: Date
}

#if os(iOS)
/// Holding first, then moving. A `DragGesture` would catch the scrolling of the page.
private struct ScrubGesture: UIGestureRecognizerRepresentable {
    let read: (CGFloat?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.12
        recognizer.allowableMovement = 12
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: read(context.converter.localLocation.x)
        default: read(nil)
        }
    }
}
#endif
