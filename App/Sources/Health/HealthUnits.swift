#if os(iOS)
import HealthKit
import HeraCore

extension HealthReader {
    /// Blood sugar in mg/dl or mmol/l, as the person set it in Apple Health. Without permission everything stays as it was.
    func followGlucoseUnit() async {
        let type = HKQuantityType(.bloodGlucose)
        guard let unit = try? await store.preferredUnits(for: [type])[type] else { return }
        let glucose: GlucoseUnit = unit.unitString.contains("mol") ? .millimoles : .milligrams
        await MainActor.run { GlucoseUnit.followHealth(glucose) }
    }

    /// Sleep that began before the days being read. A night written as one entry starts in the evening before, and without it the first
    /// of these days would lose its fasting value. Empty when it can't be read.
    func eveningSleep(before start: Date) async -> [SleepSegmentRecord] {
        let time = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-43_200), end: start, options: .strictStartDate)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: time)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await query.result(for: store)) ?? []).compactMap { sample in
            guard let stage = HealthTypes.stage(sample.value) else { return nil }
            let source = sample.sourceRevision.source
            return SleepSegmentRecord(start: sample.startDate, end: sample.endDate, stage: stage, sourceID: source.bundleIdentifier, sourceName: source.name)
        }
    }
}
#endif
