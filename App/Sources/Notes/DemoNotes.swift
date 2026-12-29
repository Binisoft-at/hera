import Foundation
import HeraCore

extension NotesDesk {
    /// For pictures: "testnote" is a new note, "testnotes" the list with some in it, "testnotes:offer" the button right after a screenshot,
    /// "testnotes:button" the button above an open sheet.
    func openDemo(_ screen: String) {
        let shelf = app.testNotes, device = TestNote.Device.current(screen: self.screen())
        for (text, place, isExported) in Self.demoNotes {
            var note = shelf.begin(at: place, on: device, picture: takePicture())
            note.text = text
            if isExported { note.exportedAt = Date() }
            shelf.save(note)
        }
        switch screen {
        case "testnote": write()
        case "testnotes:offer": screenshotTaken()
        case "testnotes:button": app.sheet = .settings
        default: showList()
        }
    }

    private static var demoNotes: [(String, TestNote.Place, Bool)] {
        [
            (tr("The line for the night could be a little thicker.", "Die Linie für die Nacht könnte etwas dicker sein."), .init(page: "metric:sleepScore", title: tr("Sleep", "Schlaf")), true),
            (tr("The chart jumps when I swipe to yesterday.", "Der Graph springt, wenn ich auf gestern wische."), .init(page: "metric:recovery", title: tr("Recovery", "Erholung")), false),
            (tr("I'd like the steps to stand further up.", "Die Schritte hätte ich gern weiter oben."), .init(page: "home", title: tr("Home", "Start")), false),
        ]
    }
}
