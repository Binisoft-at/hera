import XCTest

final class NotesMacTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func picture(_ name: String) {
        let file = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        file.name = "ui-mac-\(name)"
        file.lifetime = .keepAlways
        add(file)
    }

    private func button(_ labels: String...) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label IN %@ OR title IN %@", labels, labels)).firstMatch }

    /// Only where it can be: a search through every element of the big window takes minutes on a slow Mac.
    private var text: XCUIElement {
        let line = app.textFields.matching(identifier: "testnotes.text").firstMatch
        return line.exists ? line : app.textViews.matching(identifier: "testnotes.text").firstMatch
    }

    private func appears(_ element: @autoclosure () -> XCUIElement, within seconds: Double = 20) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat { if element().exists { return true }; usleep(500_000) } while Date() < end
        return false
    }

    func testWrite() {
        app.launchArguments = ["-Demo", "-DemoNotes", "YES"]
        app.launch()
        sleep(10)
        let new = button("New test note", "Neue Testnotiz")
        XCTAssertTrue(new.waitForExistence(timeout: 30), "no button in the bar")
        new.click()
        sleep(4)
        picture("opened")
        XCTAssertTrue(appears(text), "no editor")
        app.typeText("Vom Mac")
        picture("editor")
        app.typeKey("n", modifierFlags: [.command, .option])
        sleep(3)
        app.typeText("Zweite")
        picture("second")
        app.typeKey("w", modifierFlags: .command)
        sleep(2)
        picture("closed")
        XCTAssertFalse(text.exists, "still open")
        app.typeKey("n", modifierFlags: [.command, .option])
        sleep(2)
        let back = button("Back", "Zurück")
        XCTAssertTrue(back.exists, "no way to the list")
        if back.exists { back.click() }
        sleep(2)
        picture("list")
        XCTAssertTrue(app.staticTexts["Zweite"].firstMatch.exists || app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zweite'")).firstMatch.exists, "the second note isn't one of its own")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Vom Mac'")).firstMatch.exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Vom Mac' OR value CONTAINS 'Vom Mac'")).firstMatch.exists, "not in the list")
        let export = app.buttons.matching(identifier: "testnotes.export").firstMatch
        XCTAssertTrue(export.exists, "no export")
        if export.exists { export.click() }
        sleep(4)
        picture("save")
        // Whatever turns in the bar has to stop by itself.
        let sign = button("Ich vergleiche deine Tage", "I'm comparing your days")
        print("SIGN at first: \(sign.exists)")
        var waited = 0
        while sign.exists, waited < 300 { sleep(10); waited += 10 }
        print("SIGN gone after \(waited) s: \(!sign.exists)")
        picture("sign")
    }
}
