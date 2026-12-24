import Foundation
import BinisoftKit
import HeraCore

extension AppModel {
    /// The own card for one person. nil while Hera is still calculating, so nobody gets half a day.
    func circleCard(for link: CircleLink) -> CircleCard? {
        guard link.choice.isEmpty || (!health.isPreparing && health.progress == nil) else { return nil }
        let now = Date(), today = DayKey(now)
        return CircleCard.make(name: link.ownName, choice: link.choice, records: health.records, series: health.series,
                               goals: store.goals.filter { !$0.isFinished }.map { ($0.content, $0.startDay ?? today) }, waved: link.waved, today: today, now: now)
    }

    /// A file or link that belongs to sharing. False = it is something else.
    func openCircle(_ url: URL) -> Bool {
        let isFile = url.isFileURL && url.pathExtension.lowercased() == CircleLetter.fileExtension
        guard isFile || url.host() == "circle" || url.path() == "/i" else { return false }
        AppLog.info("Something for the circle was opened", category: "circle")
        guard !PlatformInfo.isMac else {
            toasts.show(tr("Open the invitation on your iPhone.", "Öffne die Einladung auf deinem iPhone."), symbol: "iphone")
            return true
        }
        // At once: the file may be gone a moment later.
        let letter = Result { isFile ? try CircleFile.read(url) : try CircleLetter(text: url.absoluteString, for: .hera).bytes }
        if isFile { OpenedFiles.done(url) }
        Task { @MainActor in
            // Hera may have been started by this file. Without knowing who is there she would call a friend's file a stranger's.
            for _ in 0..<25 where !circle.isLoaded { try? await Task.sleep(for: .milliseconds(400)) }
            guard circle.isLoaded else {
                return toasts.show(tr("That didn't open. Try it again in a moment.", "Das ging gerade nicht auf. Versuch es gleich noch einmal."), symbol: "info.circle.fill")
            }
            // The first words and the tour come before.
            while tour != nil || sheet == .welcome || needsWelcome { try? await Task.sleep(for: .milliseconds(400)) }
            // Unreadable bytes lead to the same page, which then says so.
            let bytes = (try? letter.get()) ?? Data()
            if case .friend(let id) = circle.receive(bytes) { open(.friend(id)) } else { open(.letter(bytes)) }
        }
        return true
    }
}
