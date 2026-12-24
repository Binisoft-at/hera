#if os(iOS)
import Foundation
import BinisoftKit
import HeraCore

extension AppModel {
    /// Gives the watch what it needs to calculate the coming night by itself. Called whenever everything has been calculated; most of the
    /// time the watch has what it needs.
    func sendNight() async {
        let now = Date()
        guard !isSandbox, !launch.isDemo, givesNight, watch.wantsNight(now: now, changedAt: health.personChangedAt) else { return }
        let tomorrow = DayKey(now) + 1
        let questions = watchQuestions(on: tomorrow).map { question in
            var question = question
            question.answer = nil
            return question
        }
        let words = NightContext.Words(persona: buddy.persona, presence: buddy.presence, questions: questions,
                                       plan: agenda(on: tomorrow).snapshotItems(timeZone: .current), alarm: MorningCenter.wake?.nextAlarm)
        do {
            guard let context = try await health.calculator.nightContext(store.inputs(sources: health.apps.sources), words: words) else { return }
            let data = try await Task.detached(priority: .utility) { try NightFile.pack(context) }.value
            // The person may have deleted the health data in the meantime.
            guard givesNight else { return }
            watch.send(night: data, madeAt: context.madeAt)
        } catch {
            AppLog.warning("The night for the watch couldn't be made: \(error.localizedDescription)", category: "watch")
        }
    }

    /// Once the health data are deleted there is still a today, made of what the person entered. The watch must not read on with it.
    private var givesNight: Bool { health.today != nil && health.sync?.hasAccessBeenAsked == true }

    /// The night as the watch calculated it: for the Lock Screen while this iPhone is locked. The pages never show it, because whoever sees
    /// them has unlocked the iPhone, and then it has its own numbers a moment later.
    func takeNight(_ night: HeraSnapshot) {
        guard !isSandbox, !launch.isDemo, night.day == DayKey(Date()), health.sync?.hasAccessBeenAsked == true else { return }
        let known = moment?.snapshot(persona: buddy.persona, presence: buddy.presence) ?? WidgetBridge.read()
        if let shown = HeraSnapshot.merged(own: night, phone: known) { WidgetBridge.publish(shown) }
        AppLog.info("The watch's night arrived\(night.isNightOnTime ? ", on time" : "")", category: "watch")
        Task { await health.refresh() }
    }
}
#endif
