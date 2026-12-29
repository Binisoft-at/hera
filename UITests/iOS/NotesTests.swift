import XCTest

final class NotesTests: XCTestCase {
    private let app = XCUIApplication()
    private var shot = 0

    override func setUp() { continueAfterFailure = true }

    private func start(_ arguments: String...) {
        // The test that hides the button must not hide it from the others.
        let shows = name.contains("testHide") ? [] : ["-hera.testNotes.button", "YES"]
        app.launchArguments = ["-Demo", "-DemoNotes", "YES"] + shows + arguments
        app.launch()
        sleep(6)
    }

    private func picture(_ name: String) {
        shot += 1
        let file = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        file.name = "ui-\(self.name.split(separator: " ").last!.dropLast())-\(shot)-\(name)"
        file.lifetime = .keepAlways
        add(file)
    }

    private func any(_ labels: String...) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    private func containing(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func button(_ labels: String...) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch }

    private var notes: XCUIElement { app.descendants(matching: .any)["testnotes.button"].firstMatch }
    private var text: XCUIElement { app.descendants(matching: .any)["testnotes.text"].firstMatch }

    /// Over an open sheet: write, close, look at the list, open the note, export.
    func testWriteAndExport() {
        start("-DemoScreen", "settings")
        XCTAssertTrue(notes.waitForExistence(timeout: 30), "no button")
        XCTAssertTrue(notes.isHittable, "button is covered")
        picture("sheet")
        notes.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10), "no editor")
        sleep(2)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "no keyboard")
        app.typeText("Der Rand ist zu schmal")
        picture("editor")
        button("Done", "Fertig").tap()
        sleep(2)
        XCTAssertFalse(text.exists, "the note is still open")
        XCTAssertTrue(any("Settings", "Einstellungen").exists, "the sheet below is gone")
        picture("back")
        notes.press(forDuration: 1.2)
        sleep(2)
        let row = containing("Der Rand ist zu schmal")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "not in the list")
        picture("list")
        row.tap()
        sleep(2)
        XCTAssertEqual(text.value as? String, "Der Rand ist zu schmal")
        picture("again")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.descendants(matching: .any)["testnotes.export"].firstMatch.tap()
        sleep(5)
        picture("share")
        // The symbol in Hera's own list below the share sheet is called "Copy" too.
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Copy', 'Kopieren'} AND identifier != 'doc.on.doc'")).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 10), "no share sheet")
        print("COPY \(copy.debugDescription.prefix(300))")
        copy.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        picture("exported")
        XCTAssertTrue(any("Handed over", "Weitergegeben", "HANDED OVER", "WEITERGEGEBEN").waitForExistence(timeout: 5), "not marked as exported")
        sleep(2)
        picture("exported-later")
    }

    /// The way everybody goes: write, done.
    func testACloseWithText() {
        start("-DemoScreen", "settings")
        XCTAssertTrue(notes.waitForExistence(timeout: 30), "no button")
        notes.tap()
        sleep(3)
        app.typeText("Mit Text")
        button("Done", "Fertig").tap()
        sleep(6)
        picture("closed")
        XCTAssertEqual(app.state, .runningForeground, "Hera ended")
        XCTAssertTrue(notes.exists, "no button afterwards")
    }

    /// Swiped away with the keyboard up.
    func testASwipeWithText() {
        start("-DemoScreen", "settings")
        XCTAssertTrue(notes.waitForExistence(timeout: 30), "no button")
        notes.tap()
        sleep(3)
        app.typeText("Gewischt")
        picture("written")
        let bar = app.navigationBars["Testnotiz"].firstMatch
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        sleep(6)
        picture("swiped")
        XCTAssertEqual(app.state, .runningForeground, "Hera ended")
        XCTAssertTrue(notes.exists, "no button afterwards")
    }

    /// Nobody touches anything for as long as the other test took when Hera ended.
    func testAWaiting() {
        start("-DemoScreen", "home")
        for _ in 0..<12 where app.state == .runningForeground { sleep(15) }
        picture("waited")
        XCTAssertEqual(app.state, .runningForeground, "Hera ended")
    }

    /// Touches beside the button reach the app, an empty note leaves nothing, and swiping down keeps what was written.
    func testBesideAndSwipe() {
        start()
        let journal = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Journal'")).firstMatch
        XCTAssertTrue(journal.waitForExistence(timeout: 20), "no tab bar")
        journal.tap()
        sleep(1)
        XCTAssertTrue(journal.isSelected, "the tab wasn't reached")
        app.swipeUp()
        picture("journal")
        notes.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        sleep(2)
        button("Done", "Fertig").tap()
        sleep(2)
        notes.press(forDuration: 1.2)
        sleep(2)
        picture("empty")
        XCTAssertTrue(containing("Noch nichts notiert").exists || containing("Nothing noted yet").exists, "the empty note stayed")
        button("Close", "Schließen").tap()
        sleep(2)
        notes.tap()
        sleep(2)
        app.typeText("Gewischt")
        let bar = app.navigationBars.firstMatch
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        sleep(2)
        XCTAssertFalse(text.exists, "swiping didn't close it")
        notes.press(forDuration: 1.2)
        sleep(2)
        let row = containing("Gewischt")
        XCTAssertTrue(row.exists, "swiping lost the note")
        row.swipeLeft()
        sleep(1)
        picture("swiped")
        button("Delete", "Löschen").tap()
        sleep(1)
        picture("deleted")
        let undo = button("Undo", "Widerrufen")
        XCTAssertTrue(undo.exists, "no undo")
        if undo.exists { undo.tap() }
        sleep(1)
        XCTAssertTrue(row.exists, "undo didn't bring it back")
    }

    /// The keyboard goes back and forth between the two windows.
    func testKeyboards() {
        start("-DemoScreen", "buddy")
        let line = app.textFields.firstMatch, area = app.textViews.firstMatch
        let field = line.waitForExistence(timeout: 15) ? line : area
        XCTAssertTrue(field.exists, "no field")
        field.tap()
        sleep(1)
        app.typeText("Eins")
        picture("below")
        notes.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        sleep(2)
        app.typeText("Oben")
        picture("above")
        XCTAssertEqual(text.value as? String, "Oben")
        button("Done", "Fertig").tap()
        sleep(2)
        field.tap()
        sleep(1)
        app.typeText("Zwei")
        picture("below-again")
        let written = field.value as? String ?? ""
        XCTAssertTrue(written.contains("Eins") && written.contains("Zwei"), written)
    }

    /// It can be moved, and pictures can be drawn on.
    func testMoveAndMark() {
        start("-DemoScreen", "recovery")
        XCTAssertTrue(notes.waitForExistence(timeout: 20))
        let before = notes.frame
        notes.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)))
        sleep(2)
        let after = notes.frame
        XCTAssertLessThan(after.midX, 100, "\(before) \(after)")
        XCTAssertLessThan(after.midY, before.midY - 50, "\(before) \(after)")
        picture("moved")
        notes.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10), "not to be tapped any more")
        sleep(2)
        button("Picture of the page", "Bild der Seite").tap()
        let drawing = app.descendants(matching: .any)["testnotes.drawing"].firstMatch
        XCTAssertTrue(drawing.waitForExistence(timeout: 10), "no page to draw on")
        sleep(1)
        picture("drawing")
        let bar = app.navigationBars.matching(NSPredicate(format: "identifier IN {'Zeichnen', 'Draw'}")).firstMatch
        let undo = bar.buttons.matching(NSPredicate(format: "label IN {'Widerrufen', 'Undo'}")).firstMatch
        XCTAssertFalse(undo.isEnabled, "something to undo before anything was drawn")
        func draw(_ from: (Double, Double), _ to: (Double, Double)) {
            drawing.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
                .press(forDuration: 0.05, thenDragTo: drawing.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)))
        }
        draw((0.1, 0.2), (0.5, 0.3))
        draw((0.2, 0.6), (0.9, 0.9))
        XCTAssertTrue(undo.isEnabled, "nothing drawn")
        picture("drawn")
        undo.tap()
        sleep(1)
        picture("undone")
        XCTAssertTrue(undo.isEnabled, "one undo takes both lines")
        bar.buttons.matching(NSPredicate(format: "label IN {'Fertig', 'Done'}")).firstMatch.tap()
        sleep(3)
        picture("after")
        XCTAssertTrue(text.exists, "the note is gone")
        // Only drawn on and without words: it stays.
        button("Done", "Fertig").tap()
        sleep(2)
        notes.press(forDuration: 1.2)
        sleep(2)
        picture("marked")
        XCTAssertTrue(containing("Ohne Text").exists || containing("Without words").exists, "the marked note is gone")
    }

    /// Connect once, then one tap sends everything, pictures too.
    func testSend() {
        start("-DemoScreen", "testnotes")
        let connect = app.descendants(matching: .any)["testnotes.connect"].firstMatch
        XCTAssertTrue(connect.waitForExistence(timeout: 20), "no way to connect")
        picture("before")
        connect.tap()
        sleep(2)
        picture("connect")
        let repository = app.descendants(matching: .any)["testnotes.repository"].firstMatch
        let token = app.descendants(matching: .any)["testnotes.token"].firstMatch, save = app.descendants(matching: .any)["testnotes.save"].firstMatch
        for _ in 0..<4 where !(save.exists && save.isHittable) { app.swipeUp() }
        XCTAssertEqual(repository.value as? String, "Binisoft-at/test-notes")
        save.tap()
        sleep(1)
        picture("token-missing")
        XCTAssertTrue(containing("Es fehlt der Token").exists || containing("The token is missing").exists, "doesn't say what is missing")
        token.tap()
        app.typeText("github_pat_madeUpForATest0000000000")
        sleep(1)
        picture("token")
        XCTAssertFalse(containing("Es fehlt der Token").exists || containing("The token is missing").exists, "the old message stays")
        if app.keyboards.firstMatch.exists { app.typeText("\n") } else { save.tap() }
        sleep(2)
        picture("connected")
        let send = app.descendants(matching: .any)["testnotes.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5), "no button to send")
        send.tap()
        sleep(2)
        picture("sent")
        XCTAssertFalse(send.exists, "still something to send")
        XCTAssertTrue(any("Handed over", "Weitergegeben", "HANDED OVER", "WEITERGEGEBEN").exists, "not marked")
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Verbindung zu Claude' OR label CONTAINS 'Connection to Claude'")).firstMatch
        for _ in 0..<4 where !(line.exists && line.isHittable) { app.swipeUp() }
        line.tap()
        sleep(2)
        picture("line")
        XCTAssertTrue(any("Disconnect", "Verbindung trennen").exists || containing("Verbindung trennen").exists, "no way to disconnect")
    }

    /// Hidden in the list, still to be reached from the settings.
    func testHide() {
        start("-DemoScreen", "home")
        notes.press(forDuration: 1.2)
        sleep(2)
        flip()
        button("Close", "Schließen").tap()
        sleep(2)
        XCTAssertFalse(notes.exists, "still there")
        picture("hidden")
        app.terminate()
        start("-DemoScreen", "settings")
        XCTAssertFalse(notes.exists, "back after a start")
        let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Testnotizen' OR label BEGINSWITH 'Test notes'")).firstMatch
        for _ in 0..<8 where !(entry.exists && entry.isHittable) { app.swipeUp() }
        entry.tap()
        sleep(2)
        picture("in-settings")
        button("New note", "Neue Notiz").tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        sleep(2)
        app.typeText("Aus den Einstellungen")
        picture("editor-in-settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        XCTAssertTrue(containing("Aus den Einstellungen").exists, "not in the list")
        picture("list-in-settings")
        flip()
        XCTAssertTrue(notes.waitForExistence(timeout: 5), "doesn't come back")
    }

    private func flip() {
        let toggle = app.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "no switch")
        let inside = toggle.switches.firstMatch
        if inside.exists { inside.tap() } else { toggle.tap() }
        sleep(1)
    }
}
