import XCTest

final class HanziUITests: XCTestCase {
    private enum ScrollTarget { case automatic, above, below }

    /// Each accessibility query traverses the hosted simulator's view tree.
    /// Wait only if needed and stop scrolling as soon as the target is ready.
    @MainActor
    private func tapVisible(_ target: XCUIElement, id: String, in app: XCUIApplication,
                            timeout: TimeInterval, swipes: Int, scroll: ScrollTarget = .automatic) {
        guard target.exists || target.waitForExistence(timeout: timeout) else {
            XCTFail("Missing \(id)")
            return
        }
        for attempt in 0...swipes {
            if target.isHittable {
                target.tap()
                return
            }
            guard attempt < swipes else { break }
            // Buttons above a preserved scroll position can have a negative
            // midpoint. A lazy row without a frame needs an explicit direction.
            let frame = target.frame
            let above = scroll == .above ||
                (scroll == .automatic && !frame.isEmpty && frame.midY < app.frame.midY)
            if above { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTFail("Could not tap \(id)")
    }

    @MainActor
    func testDrawAcrossTabsAndSwipeTheDeck() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hanzi-walk", "-clear-example", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func find(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            tapVisible(find(id), id: id, in: app, timeout: 10, swipes: 0)
        }
        func draw(_ start: CGVector, _ finish: CGVector) {
            let pad = find("card.pad")
            XCTAssertTrue(pad.waitForExistence(timeout: 6))
            let point = pad.coordinate(withNormalizedOffset: start)
            point.press(forDuration: 0.08, thenDragTo: pad.coordinate(withNormalizedOffset: finish),
                        withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        func move(_ right: Bool, short: Bool = false) {
            let text = find("card.text")
            XCTAssertTrue(text.waitForExistence(timeout: 6))
            let y = (text.frame.midY - app.frame.minY) / app.frame.height
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: short ? 0.42 : 0.22, dy: y))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: short ? 0.55 : 0.78, dy: y))
            (right ? a : b).press(forDuration: 0.05, thenDragTo: right ? b : a,
                                  withVelocity: .slow, thenHoldForDuration: 0.08)
        }

        XCTAssertTrue(find("tab.Cards").waitForExistence(timeout: 25))
        tap("tab.Cards")
        tap("cards.writing")
        XCTAssertTrue(find("card.flip").waitForExistence(timeout: 6))
        XCTAssertFalse(find("card.flip").isEnabled)
        XCTAssertFalse(find("card.reading").exists)
        draw(CGVector(dx: 0.52, dy: 0.2), CGVector(dx: 0.52, dy: 0.8))
        XCTAssertTrue(app.staticTexts["1 stroke"].waitForExistence(timeout: 5))
        XCTAssertFalse(find("card.skipWriting").exists)
        tap("tab.Cards")
        let keep = app.alerts.buttons["Keep writing"]
        XCTAssertTrue(keep.waitForExistence(timeout: 6))
        keep.tap()
        XCTAssertTrue(app.staticTexts["1 stroke"].waitForExistence(timeout: 5))
        tap("tab.Notebook")
        XCTAssertTrue(find("settings").waitForExistence(timeout: 6))
        tap("tab.Cards")
        XCTAssertTrue(app.staticTexts["1 stroke"].waitForExistence(timeout: 5))
        tap("card.undo")
        XCTAssertTrue(find("card.skipWriting").waitForExistence(timeout: 6))
        XCTAssertFalse(find("card.flip").isEnabled)
        tap("card.inkHint")
        XCTAssertTrue(find("card.inkClue").waitForExistence(timeout: 6))
        tap("card.inkHint")
        tap("card.inkHint")
        draw(CGVector(dx: 0.15, dy: 0.52), CGVector(dx: 0.85, dy: 0.48))
        XCTAssertTrue(find("card.flip").isEnabled)
        tap("card.flip")
        XCTAssertTrue(find("card.writing.result").waitForExistence(timeout: 6))
        XCTAssertTrue(find("card.rate.Again").exists)
        XCTAssertFalse(find("card.rate.Good").exists)
        XCTAssertEqual(find("card.defer").label, "Skip rating")
        tap("card.defer")
        tap("back")
        tap("cards.start")
        XCTAssertTrue(find("card.text").waitForExistence(timeout: 6))
        XCTAssertEqual(find("card.text").label, "米")
        move(true, short: true)
        XCTAssertEqual(find("card.text").label, "米")
        XCTAssertFalse(find("card.reading").exists)
        move(false)
        XCTAssertEqual(find("card.text").label, "饭")
        XCTAssertFalse(find("card.reading").exists)
        move(true)
        XCTAssertTrue(find("card.reading").waitForExistence(timeout: 6))
        move(true)
        XCTAssertTrue(find("card.flip").waitForExistence(timeout: 6))
        XCTAssertFalse(find("card.reading").exists)
        XCTAssertEqual(find("card.text").label, "你")
    }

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
            tapVisible(element(id), id: id, in: app, timeout: 10, swipes: 3, scroll: .below)
        }

        XCTAssertTrue(element("ink.饭").waitForExistence(timeout: 25))
        XCTAssertFalse(element("meaning").exists)
        tap("picture.hint")
        XCTAssertTrue((element("picture.hint").value as? String)?.lowercased().contains("rice") == true)
        XCTAssertFalse(element("meaning").exists)
        XCTAssertFalse(element("practice").exists)
        element("ink.饭").coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42)).tap()
        XCTAssertTrue(element("meaning").waitForExistence(timeout: 5))
        XCTAssertTrue(element("part.0").isSelected)
        tap("part.1")
        XCTAssertTrue(element("part.1").isSelected)
        tap("save")
        // iOS can report isHittable for a sliver of a button at a scroll
        // boundary. Reveal the whole row before tapping at its center.
        let practice = element("practice")
        XCTAssertTrue(practice.waitForExistence(timeout: 8))
        let tabs = element("tab.Cards")
        XCTAssertTrue(tabs.exists)
        let bottom = tabs.frame.minY
        let viewport = app.scrollViews.firstMatch.frame
        XCTAssertLessThanOrEqual(viewport.maxY, bottom + 1)
        if practice.frame.maxY > bottom {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.68))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.38))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertGreaterThanOrEqual(practice.frame.minY, viewport.minY)
        XCTAssertLessThanOrEqual(practice.frame.maxY, bottom + 1)
        XCTAssertTrue(practice.isHittable)
        practice.tap()
        let rating = element("rate.Good")
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(rating.frame.minY, viewport.minY)
        XCTAssertLessThanOrEqual(rating.frame.maxY, bottom + 1)
        XCTAssertTrue(rating.isHittable)
        rating.tap()
        XCTAssertTrue(element("review.saved").waitForExistence(timeout: 5))
        tap("tab.Cards")
        tap("cards.start")
        XCTAssertTrue(element("card.text").waitForExistence(timeout: 8))
        XCTAssertFalse(element("card.meaning").exists)
        XCTAssertFalse(element("card.reading").exists)
        tap("card.context")
        XCTAssertFalse(element("card.meaning").exists)
        tap("card.flip")
        XCTAssertTrue(element("card.meaning").waitForExistence(timeout: 5))
        XCTAssertTrue(element("card.reading").exists)
        tap("card.trace")
        let pad = element("card.pad")
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        let from = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["1 stroke"].waitForExistence(timeout: 5))
        tap("card.rate.Good")
        XCTAssertTrue(element("card.flip").waitForExistence(timeout: 5))
        XCTAssertFalse(element("card.meaning").exists)
        tap("back")
        tap("tab.Places")
        tap("place.menu")
        tap("place.listen")
        tap("listen.replay")
        tap("listen.slow")
        XCTAssertFalse(element("listen.meaning").exists)
        tap("picture.hint")
        XCTAssertFalse(element("listen.meaning").exists)
        tap("listen.show")
        XCTAssertTrue(element("listen.meaning").waitForExistence(timeout: 5))
        tap("back")
        tap("back")
        tap("sign")
        tap("sample.family")
        tap("ink.family.4")
        XCTAssertTrue(element("ink.family.4").label.contains("You"))
        XCTAssertTrue(element("ink.family.4").label.contains("想家了"))
        XCTAssertTrue(element("sample.hear").waitForExistence(timeout: 5))
        tap("sample.play")
        XCTAssertTrue(element("find.line.妈妈").waitForExistence(timeout: 5))
        XCTAssertTrue(element("find.line.妈妈").label.contains("19:36"))
        tap("find.format")
        XCTAssertEqual(element("find.line.妈妈").label, "妈妈")
        XCTAssertFalse(element("find.answer").exists)
        tap("back")
        XCTAssertTrue(element("sample.hear").waitForExistence(timeout: 5))
        tap("back")
        tap("sign.example.牛肉面")
        XCTAssertTrue(element("cues.Pictures").waitForExistence(timeout: 5))
        XCTAssertTrue(element("cues.Hanzi").isSelected)
        tap("cues.Pictures")
        XCTAssertTrue(element("cues.Pictures").isSelected)
        tap("cues.Readings")
        XCTAssertTrue(element("cues.Readings").isSelected)
        tap("cues.Hanzi")
        tap("sign.find")
        tap("find.slow")
        tap("picture.hint")
        XCTAssertFalse(element("find.answer").exists)
        tap("find.line.蛋炒饭")
        XCTAssertTrue(element("find.retry").waitForExistence(timeout: 5))
        XCTAssertFalse(element("find.answer").exists)
        tap("find.line.牛肉面")
        XCTAssertTrue(element("find.answer").waitForExistence(timeout: 5))
        tap("find.next")
        tap("find.line.牛肉面")
        tap("find.show")
        tap("find.next")
        XCTAssertTrue(element("cues.Hanzi").waitForExistence(timeout: 5))
        XCTAssertTrue(element("cues.Hanzi").isSelected)
        tap("term.牛肉面")
        XCTAssertTrue(element("reveal").waitForExistence(timeout: 5))
        XCTAssertFalse(element("meaning").exists)
        tap("reveal")
        XCTAssertTrue(element("meaning").waitForExistence(timeout: 5))
        // Return to the populated menu through search. A second sign reader
        // would be blank and leave another Back step behind.
        tap("search")
        tap("lookup.scan")
        XCTAssertTrue(element("term.牛肉面").waitForExistence(timeout: 8))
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
        // Saved is a lazy list below Reading and writing and Ink stamps.
        // Bring the row on screen, then distinguish a bookmark from a recent read.
        let saved = element("term.饭")
        for _ in 0..<3 {
            if saved.exists && saved.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(saved.isHittable)
        saved.tap()
        XCTAssertTrue(element("save").waitForExistence(timeout: 5))
        XCTAssertEqual(element("save").label, "Remove bookmark")
        tap("back")
        tapVisible(element("notebook.stamps"), id: "notebook.stamps", in: app, timeout: 10, swipes: 3)
        tap("stamp.rice")
        tap("stamp.play")
        tap("picture.hint")
        XCTAssertFalse(element("spot.answer").exists)
        tap("spot.蛋炒饭")
        XCTAssertTrue(element("spot.retry").waitForExistence(timeout: 6))
        XCTAssertFalse(element("spot.next").exists)
        for key in ["米饭", "蛋炒饭", "吃饭了吗"] {
            tap("spot." + key)
            XCTAssertTrue(element("spot.answer").waitForExistence(timeout: 5))
            tap("spot.next")
        }
        XCTAssertTrue(element("spot.complete").waitForExistence(timeout: 6))
    }
}

extension HanziUITests {
    @MainActor
    func testReadChoiceAndSavedLine() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hanzi-walk", "-clear-example", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            tapVisible(element(id), id: id, in: app, timeout: 10, swipes: 4)
        }
        XCTAssertTrue(element("tab.Cards").waitForExistence(timeout: 25))
        tap("tab.Cards")
        tap("readings.start")
        XCTAssertFalse(element("scene.key").exists)
        tap("scene.words")
        let first = element("word.1.0")
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        // Two full-width characters take more than the minimum hit target.
        // A punctuation mark must not compress the preceding button to “…”.
        XCTAssertGreaterThan(first.frame.width, 50)
        for id in ["word.1.2", "word.1.8"] {
            let word = element(id)
            XCTAssertTrue(word.waitForExistence(timeout: 5), id)
            XCTAssertGreaterThanOrEqual(word.frame.width, first.frame.width - 1, id)
        }
        tap("word.0.1")
        XCTAssertTrue(element("inspect.line").waitForExistence(timeout: 5))
        tap("hints.next")
        XCTAssertFalse(element("hints.layer.pinyin").exists)
        XCTAssertFalse(element("hints.layer.meaning").exists)
        tap("inspect.close")
        tap("scene.hint")
        tap("scene.choice.0")
        XCTAssertTrue(element("scene.retry").waitForExistence(timeout: 5))
        XCTAssertFalse(element("scene.key").exists)
        tap("scene.choice.1")
        XCTAssertTrue(element("scene.key").waitForExistence(timeout: 5))
        tap("scene.next")
        tap("scene.choice.2")
        tap("scene.next")
        tap("scene.words")
        tap("word.1.3")
        tap("inspect.part.0")
        tap("scene.save")
        tap("inspect.close")
        tap("scene.choice.0")
        XCTAssertTrue(element("scene.result").waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-hanzi-walk"]
        app.launch()
        XCTAssertTrue(element("tab.Cards").waitForExistence(timeout: 25))
        tap("tab.Cards")
        tap("cards.saved")
        XCTAssertEqual(element("card.text").waitForExistence(timeout: 5), true)
        tap("card.flip")
        tap("readings.source")
        XCTAssertTrue(element("scene.words").waitForExistence(timeout: 5))
        XCTAssertTrue(element("line.1").exists)
        tap("back")
        XCTAssertTrue(element("card.reading").waitForExistence(timeout: 5))
        tap("back")
        // Cards remembers where we opened Saved cards. Start is above it.
        tapVisible(element("cards.start"), id: "cards.start", in: app, timeout: 10, swipes: 4, scroll: .above)
        XCTAssertTrue(element("card.occurrence").waitForExistence(timeout: 5))
        tap("card.flip")
        XCTAssertTrue(element("card.reading").waitForExistence(timeout: 5))
        XCTAssertEqual(element("card.reading").label, "huán")
        tap("card.save")
        XCTAssertEqual(element("card.reading").label, "huán")
        XCTAssertTrue(element("readings.source").exists)
        tap("card.save")
        XCTAssertEqual(element("card.reading").label, "huán")
    }
}

extension HanziUITests {
    @MainActor
    func testTryHintsWithoutGrading() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hanzi-walk", "-clear-example", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func find(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            tapVisible(find(id), id: id, in: app, timeout: 12, swipes: 3)
        }
        XCTAssertTrue(find("tab.Cards").waitForExistence(timeout: 25))
        tap("tab.Cards")
        tap("cards.hints")
        tap("hints.try")
        tap("hints.next")
        XCTAssertTrue(find("hints.layer.association").waitForExistence(timeout: 6))
        XCTAssertFalse(find("hints.layer.meaning").exists)
        tap("sample.1")
        XCTAssertFalse(find("hints.layer.association").exists)
        tap("hints.choose")
        tap("hint.pinyin")
        XCTAssertTrue(find("hints.layer.pinyin").waitForExistence(timeout: 6))
        XCTAssertFalse(find("hints.layer.meaning").exists)
        XCTAssertFalse(find("card.rate.Good").exists)
    }
}

extension HanziUITests {
    @MainActor
    func testTaiwanFormsAndUnrecordedPreview() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-hanzi-walk", "-clear-example", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func find(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func tap(_ id: String) {
            tapVisible(find(id), id: id, in: app, timeout: 12, swipes: 5)
        }
        XCTAssertTrue(find("tab.Cards").waitForExistence(timeout: 25))
        tap("reveal")
        XCTAssertTrue(find("meaning").waitForExistence(timeout: 5))
        tap("tab.Cards")
        tap("cards.taiwan")
        tap("course.language")
        tap("language.taiwan")
        tap("back")
        tap("course.alerts")
        tap("alerts.preview")
        XCTAssertFalse(find("quiz.lesson").exists)
        tap("quiz.hint")
        XCTAssertTrue(find("quiz.lesson").waitForExistence(timeout: 5))
        XCTAssertFalse(find("quiz.answer").exists)
        tap("quiz.choice.1")
        XCTAssertTrue(find("quiz.answer").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Preview only. No practice recorded."].exists)
        tap("preview.close")
        tap("back")
        tap("back")
        tap("tab.Explore")
        XCTAssertFalse(find("form.simplified").exists)
        XCTAssertFalse(find("meaning").exists)
        tap("reveal")
        XCTAssertTrue(find("form.simplified").waitForExistence(timeout: 5))
        tap("form.simplified")
        XCTAssertTrue(find("forms.close").waitForExistence(timeout: 5))
        tap("forms.close")
        tap("tab.Cards")
        tap("cards.phrases")
        tap("phrases.quick")
        XCTAssertTrue(find("rehearse.reveal").waitForExistence(timeout: 5))
        XCTAssertFalse(find("rehearse.answer.han").exists)
        XCTAssertFalse(find("recall.Good").exists)
        XCTAssertEqual(find("phrase.save.understand.slow").label, "Save phrase")
        tap("rehearse.cue.slow")
        tap("rehearse.reveal")
        XCTAssertTrue(find("rehearse.answer.han").waitForExistence(timeout: 5))
        tap("recall.Good")
        XCTAssertTrue(find("rehearse.reveal").waitForExistence(timeout: 5))
        XCTAssertFalse(find("rehearse.answer.han").exists)
    }
}
