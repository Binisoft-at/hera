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

    func testWrite() {
        app.launchArguments = ["-Demo", "-DemoNotes", "YES"]
        app.launch()
        sleep(10)
        let new = button("New test note", "Neue Testnotiz")
        XCTAssertTrue(new.waitForExistence(timeout: 30), "no button in the bar")
        new.click()
        let text = app.descendants(matching: .any)["testnotes.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10), "no editor")
        sleep(2)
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
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Vom Mac' OR value CONTAINS 'Vom Mac'")).firstMatch.exists, "not in the list")
        let export = app.descendants(matching: .any)["testnotes.export"].firstMatch
        XCTAssertTrue(export.exists, "no export")
        if export.exists { export.click() }
        sleep(4)
        picture("save")
    }
}
