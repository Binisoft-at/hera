import SwiftUI
import HeraCore

/// The page behind a value of the Biological Age, with the name on its chip.
struct BioPage: Hashable {
    enum Kind: Hashable {
        case metric(MetricID)
        /// A lab value by its id in the library.
        case marker(String)
        case smoking
    }

    let kind: Kind
    let title: String
    var symbol: String?
}

extension AppPlace {
    /// Shows the page of a metric, from wherever it was opened.
    var isMetric: Bool {
        switch self {
        case .metric: true
        case .contributor(let page, _): if case .metric = page.kind { true } else { false }
        default: false
        }
    }
}

/// The chips of a page that was opened from Biology: the values of one group, or the nine of the blood test.
struct BioChips: View {
    let pages: [BioPage]
    @Binding var selection: BioPage

    var body: some View {
        if pages.count > 1 {
            ChipRow(items: pages, selection: $selection, title: { $0.title }, symbol: { $0.symbol })
                // The row scrolls to the edges of the screen, the cards below don't.
                .padding(.horizontal, -Space.large)
        }
    }
}

/// Goes through the values of a group without another page on the stack.
struct ContributorView: View {
    let pages: [BioPage]
    @State private var page: BioPage

    init(page: BioPage, among pages: [BioPage]) {
        self.pages = pages
        _page = State(initialValue: page)
    }

    var body: some View {
        let chips = BioChips(pages: pages, selection: $page)
        switch page.kind {
        case .metric(let metric): MetricDetailView(metric: metric, chips: chips)
        case .marker(let id): BiomarkerDetailView(id: id, chips: chips)
        case .smoking: SmokingView(chips: chips)
        }
    }
}
