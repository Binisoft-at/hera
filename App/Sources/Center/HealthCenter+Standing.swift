import Foundation
import BinisoftKit
import HeraCore

extension HealthCenter {
    /// Takes over the scores of Maria, George and Nina when their files have changed, and asks for the calculation they need.
    func readSisters() async {
        guard !isDemo, !isMirror, let root = AppsState.folder else { return }
        let inbox = SisterInbox.shared, before = inbox.reading
        let look = Task {
            await before?.value
            await takeSisters(from: root)
        }
        inbox.reading = look
        await look.value
    }

    private func takeSisters(from root: URL) async {
        // After "Delete health data" they wait together with Serena's nights.
        guard !isSerenaPaused else { return }
        var movesStanding = false
        for app in SisterScoreFile.supportedApps {
            guard let look = try? await calculator.readSister(app, in: root) else { continue }
            SisterInbox.shared.take(look, from: app)
            guard !look.changedKinds.isEmpty else { continue }
            AppLog.info("The scores of \(app.name) have changed", category: "apps")
            // Nina's number is the Nutrition score of the day, and a run works out the Health Score as well.
            if look.changedKinds.contains(.nutrition), let first = look.firstChanged { recalculate(from: first) } else { movesStanding = true }
            if app == .nina, look.isNewSource || look.hasStopped { setChangedScores(look.hasStopped ? .withoutNina : .nina) }
        }
        rememberApps()
        if movesStanding { refreshStanding() }
    }

    /// Works out the Health Score once more, without the days. Several quick changes become one.
    func refreshStanding() {
        guard !isMirror else { return }
        Task {
            let ticket = await calculator.askForStanding()
            try? await Task.sleep(for: .milliseconds(400))
            // The run may still need this answer, and two at once would only wait for each other.
            while isCalculating { try? await Task.sleep(for: .milliseconds(200)) }
            guard await calculator.isNewest(ticket), phase == .ready else { return }
            do {
                let fresh = try await calculator.refreshStanding(inputs: store.inputs(sources: apps.sources))
                guard await calculator.isNewest(ticket), fresh != standing else { return }
                standing = fresh
                series.take(fresh)
                version += 1
                onResult?()
            } catch {
                AppLog.error("The Health Score couldn't be worked out: \(error.localizedDescription)", category: "scores")
            }
        }
    }
}
