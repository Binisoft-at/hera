import SwiftUI
import Accessibility
import HeraCore

/// The day as sound and as single values for VoiceOver, which can't see the drawing.
struct RibbonDescriptor: AXChartDescriptorRepresentable {
    let ribbon: DayRibbon
    let unit: MetricID

    func makeChartDescriptor() -> AXChartDescriptor {
        let start = ribbon.domain.lowerBound, minutes = ribbon.domain.upperBound.timeIntervalSince(start) / 60, zone = ribbon.timeZone, unit = unit
        let times = AXNumericDataAxisDescriptor(title: tr("Time", "Uhrzeit"), range: 0...minutes, gridlinePositions: []) {
            ClockTime(start.addingTimeInterval($0 * 60), timeZone: zone).text
        }
        let values = AXNumericDataAxisDescriptor(title: ribbon.title, range: ribbon.scale, gridlinePositions: ribbon.lines) { unit.text($0) }
        return AXChartDescriptor(title: tr("\(ribbon.title) through the day", "\(ribbon.title) durch den Tag"), summary: nil, xAxis: times, yAxis: values,
                                 additionalAxes: [], series: series(from: start))
    }

    /// The phases cut the drawing, not the sound: only a real gap begins a new part.
    private func series(from start: Date) -> [AXDataSeriesDescriptor] {
        var parts: [(isForecast: Bool, points: [DayRibbon.Point])] = []
        for piece in ribbon.pieces {
            if let last = parts.last, last.isForecast == piece.isForecast, let end = last.points.last, let next = piece.points.first,
               next.date.timeIntervalSince(end.date) <= 1_200 {
                parts[parts.count - 1].points += piece.points.filter { $0.date > end.date }
            } else {
                parts.append((piece.isForecast, piece.points))
            }
        }
        return parts.map { part in
            AXDataSeriesDescriptor(name: part.isForecast ? tr("Forecast", "Vorschau") : tr("Measured", "Gemessen"), isContinuous: true, dataPoints: part.points.map {
                AXDataPoint(x: $0.date.timeIntervalSince(start) / 60, y: $0.value)
            })
        }
    }
}
