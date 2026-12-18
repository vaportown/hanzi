import XCTest

final class HanziUITests: XCTestCase {
    @MainActor
    func testTapPracticeAndRecover() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hanzi-walk", "-clear-example", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            let target = element(id)
            XCTAssertTrue(target.waitForExistence(timeout: 10), id)
            for _ in 0..<3 where !target.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(target.isHittable, id)
            target.tap()
        }

        XCTAssertTrue(element("ink.饭").waitForExistence(timeout: 25))
        XCTAssertFalse(element("meaning").exists)
        element("ink.饭").coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42)).tap()
        XCTAssertTrue(element("meaning").waitForExistence(timeout: 5))
        XCTAssertTrue(element("part.0").isSelected)
        tap("part.1")
        XCTAssertTrue(element("part.1").isSelected)
        tap("save")
        tap("practice")
        tap("rate.Good")
        XCTAssertTrue(element("review.saved").waitForExistence(timeout: 5))
        tap("tab.Atlas")
        tap("cell.米饭")
        XCTAssertTrue(element("meaning").waitForExistence(timeout: 5))
        tap("back")
        tap("tab.Places")
        tap("sign")
        tap("sign.example.牛肉面")
        tap("term.牛肉面")
        XCTAssertTrue(element("meaning").waitForExistence(timeout: 5))
        tap("back")
        tap("back")
        tap("tab.Notebook")
        tap("settings")
        tap("updates")
        let status = element("updates.status")
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("offline"))
        tap("back")
        tap("tab.Explore")
        XCTAssertTrue(element("ink.饭").waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-hanzi-walk"]
        app.launch()
        XCTAssertTrue(element("tab.Notebook").waitForExistence(timeout: 25))
        tap("tab.Notebook")
        XCTAssertTrue(element("term.饭").waitForExistence(timeout: 5))
    }
}
