import XCTest

/// The app as a person works it, on a simulator or a phone. Every test gets an empty home of its own and leaves nobody's plans touched.
/// A picture of each step is kept with the result.
@MainActor final class JourneyTests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    /// `place` is "sample" to begin with the sample open, "welcome" for the first pages, or anything else for the list of plans.
    private func start(_ place: String = "home", dark: Bool = false, letters: String? = nil, keep: Bool = false, files: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchEnvironment = ["LINTEL_TEST": place, "LINTEL_SCHEME": dark ? "dark" : "light"]
        // A simulator can read the Mac's files, so the drawings needn't be copied into the test.
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("LintelTests/Fixtures")
        for (k, v) in files { app.launchEnvironment[k] = fixtures.appendingPathComponent(v).path }
        if keep { app.launchEnvironment["LINTEL_KEEP"] = "1" }
        if let letters { app.launchArguments = ["-UIPreferredContentSizeCategoryName", letters] }
        app.launch()
    }
    private func shoot(_ name: String) { let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func find(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @discardableResult private func tap(_ id: String, _ line: UInt = #line) -> XCUIElement { let e = find(id); XCTAssert(e.waitForExistence(timeout: 12), "\(id) isn't there", line: line); e.tap(); return e }
    private func press(_ name: String, _ line: UInt = #line) { let e = app.buttons[name].firstMatch; XCTAssert(e.waitForExistence(timeout: 12), "\(name) isn't there", line: line); e.tap() }
    private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
    private func doors() -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'door ' AND NOT identifier CONTAINS 'panel'")) }
    /// Scrolls until something can be touched.
    private func reach(_ id: String) -> XCUIElement { let e = find(id); for _ in 0..<12 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }; return e }

    func testTheFirstPages() {
        start("welcome"); shoot("1 welcome"); tap("next"); tap("next"); shoot("2 welcome"); tap("next")
        XCTAssert(find("choose file").waitForExistence(timeout: 5)); shoot("3 home")
    }

    func testFromTheSampleToAFinalOrder() {
        start("home"); tap("sample"); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); shoot("1 plan")
        tab("Check"); shoot("2 check"); tap("check one by one"); XCTAssert(find("accept").waitForExistence(timeout: 6)); shoot("3 first door")
        // The plan stays in sight above the panel, and accepting leads to the next door by itself.
        XCTAssert(find("accept").frame.minY > app.windows.firstMatch.frame.height * 0.55, "the panel hides the plan")
        for _ in 0..<14 { let b = find("accept"); if !b.exists || b.label == "Accepted" { break }; b.tap(); usleep(350_000) }
        shoot("4 all accepted"); app.swipeDown(velocity: .fast); if find("accept").exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap() }
        tab("Check"); shoot("5 what is left"); tab("Order"); shoot("6 order")
        reach("workshop").tap(); shoot("7 workshop"); if find("these are mine").waitForExistence(timeout: 3) { find("these are mine").tap() }; shoot("8 confirmed")
    }

    func testMeasuringByTouch() {
        start("sample"); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); tap("measure"); let plan = find("plan")
        // The long dimension line under the flat, 43'-3½" from end to end, wherever the sheet stands on this screen.
        let box = plan.frame, k = min(box.width * 0.9 / 1.43, box.height * 0.9), mid = CGPoint(x: box.midX, y: box.midY); _ = k
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { plan.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: mid.x - box.minX + x * box.width, dy: mid.y - box.minY + y * box.width)) }
        at(-0.363, 0.288).press(forDuration: 0.4); at(0.217, 0.288).press(forDuration: 0.4)
        let field = find("real length"); XCTAssert(field.waitForExistence(timeout: 6)); shoot("1 measure"); field.typeText("43'-3 1/2\""); shoot("2 typed")
        let keep = find("keep scale"); XCTAssert(keep.exists || find("set scale").exists); XCTAssert((keep.exists ? keep : find("set scale")).isHittable, "the keyboard hides the button")
    }

    func testCorrectingADoorAndTakingItBack() {
        start("sample"); let first = doors().firstMatch; XCTAssert(first.waitForExistence(timeout: 20)); let was = first.label; first.tap()
        find("door panel").swipeUp(); app.swipeUp(); let swap = find("swap hinge"); for _ in 0..<4 where !swap.isHittable { app.swipeDown() }; shoot("1 panel"); swap.tap(); shoot("2 swapped")
        for _ in 0..<3 where find("door panel").exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09)).press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))) }
        XCTAssert(find("undo").waitForExistence(timeout: 5)); let now = doors().matching(identifier: first.identifier).firstMatch.label; XCTAssertNotEqual(was, now, "the hand hasn't changed")
        tap("undo"); XCTAssertEqual(find(first.identifier).label, was); tap("redo"); XCTAssertEqual(find(first.identifier).label, now); shoot("3 back on the plan")
    }

    func testTurningThePhoneKeepsEverything() {
        start("sample"); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); let count = doors().count, chosen = doors().firstMatch.identifier; doors().firstMatch.tap(); XCTAssert(find("accept").waitForExistence(timeout: 5))
        for (n, way) in [(1, UIDeviceOrientation.landscapeLeft), (2, .landscapeRight), (3, .portrait)] {
            XCUIDevice.shared.orientation = way; sleep(2); shoot("\(n) turned"); XCTAssert(find("accept").waitForExistence(timeout: 5), "the chosen door is lost on turning")
            let door = find(chosen).frame, plan = find("plan").frame, panel = find("accept").frame
            XCTAssert(plan.contains(door), "the door at \(door) has left the plan at \(plan)"); XCTAssertFalse(door.intersects(panel), "the panel covers the door")
        }
        XCTAssertEqual(doors().count, count)
    }

    func testEveryPageInTheDark() {
        start("sample", dark: true); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); shoot("1 plan"); doors().firstMatch.tap(); XCTAssert(find("accept").waitForExistence(timeout: 5)); shoot("2 door")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); tab("Check"); shoot("3 check"); tab("Order"); shoot("4 order")
        for (n, id) in ["quotation", "cutting", "fittings", "on site", "workshop"].enumerated() { reach(id).tap(); sleep(1); shoot("\(5 + n) \(id)"); app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
        tab("Compare"); tap("sample earlier"); sleep(4); shoot("10 compare")
    }

    func testTheLargestLetters() {
        start("home", letters: "UICTContentSizeCategoryAccessibilityXXXL"); XCTAssert(find("choose file").waitForExistence(timeout: 8)); shoot("1 home"); reach("sample").tap(); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); shoot("2 plan")
        doors().firstMatch.tap(); XCTAssert(find("accept").waitForExistence(timeout: 5)); shoot("3 door"); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        tab("Check"); shoot("4 check"); tab("Order"); shoot("5 order")
    }

    func testClosingTheAppLosesNothing() {
        start("sample"); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); doors().firstMatch.tap(); tap("accept"); sleep(2); app.terminate()
        start("home", keep: true); let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sample flat'")).firstMatch; XCTAssert(row.waitForExistence(timeout: 8)); XCTAssert(row.label.contains("to settle"), row.label); shoot("1 list"); row.tap()
        XCTAssert(doors().matching(NSPredicate(format: "label CONTAINS 'Accepted'")).firstMatch.waitForExistence(timeout: 20), "the accepted door isn't accepted any more"); shoot("2 opened again")
    }

    /// Doors that should look alike are gone through together, and one that is pointed at stays open.
    func testCheckingSideBySide() {
        start("sample"); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); tab("Check"); tap("check side by side"); XCTAssert(find("all right").waitForExistence(timeout: 5)); sleep(2); shoot("1 doubtful")
        var pages = 0; app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cut '")).firstMatch.tap(); shoot("2 pointed at"); tap("all right"); pages += 1
        while find("all right").exists, pages < 30 { sleep(1); if pages < 6 { shoot("\(pages + 2) page") }; let more = find("all right").label == "See the rest"; tap("all right"); if more { sleep(1); tap("all right") }; pages += 1 }
        XCTAssert(find("finish check").waitForExistence(timeout: 4)); shoot("9 finished"); print("PAGES \(pages)"); tap("finish check"); sleep(1); shoot("99 the one pointed at")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); sleep(1); tab("Check"); XCTAssert(app.staticTexts["10 of 10 doors checked by you"].waitForExistence(timeout: 5)); tap("undo"); XCTAssertFalse(app.staticTexts["10 of 10 doors checked by you"].waitForExistence(timeout: 1))
    }

    /// A hundred doors on three floors, and how many taps they take.
    func testCheckingABuilding() {
        start("file", files: ["LINTEL_OPEN": "Three floors, issue B.pdf"]); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); tab("Check"); shoot("1 check"); tap("every sheet"); XCTAssert(app.staticTexts["0 of 105 doors checked by you"].waitForExistence(timeout: 10)); shoot("1b every sheet"); tap("check side by side"); var pages = 0; while find("all right").waitForExistence(timeout: 2), pages < 40 { sleep(1); if pages < 4 { shoot("\(pages + 2) page") }; let more = find("all right").label == "See the rest"; tap("all right"); if more { sleep(1); XCTAssertNotEqual(find("all right").label, "See the rest"); tap("all right") }; pages += 1 }; shoot("9 finished"); print("PAGES building \(pages)"); XCTAssert(app.staticTexts["105 doors checked"].exists)
    }

    /// Three floors in their next issue: what changed, sheet by sheet, and what it does to the order.
    func testANewIssueOfAWholeSet() {
        start("file", files: ["LINTEL_OPEN": "Three floors, issue B.pdf", "LINTEL_AGAINST": "Three floors, issue A.pdf"]); XCTAssert(doors().firstMatch.waitForExistence(timeout: 20)); shoot("1 plan of a set")
        tab("Compare"); let sum = find("changes"); XCTAssert(sum.waitForExistence(timeout: 20)); XCTAssert(sum.label.hasPrefix("12 changes on 3 of 3 sheets"), sum.label); shoot("2 what changed")
        app.swipeUp(); shoot("3 further down"); let moved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Moved'")); for _ in 0..<8 where !(moved.firstMatch.exists && moved.firstMatch.isHittable) { app.swipeUp(velocity: .slow) }; moved.element(boundBy: moved.count - 1).tap(); sleep(2); shoot("4 a change on another sheet")
    }

    /// A message with sizes becomes a final order without any drawing.
    func testFromAListToAnOrder() {
        start("home"); tap("from a list"); tap("example list"); XCTAssertFalse(find("make order").isEnabled); shoot("1 questions")
        reach("left is clockwise").tap(); let feet = app.buttons["2'-6\" x 7'-0\""]; for _ in 0..<6 where !(feet.exists && feet.isHittable) { app.swipeUp(velocity: .slow) }; feet.tap()
        for _ in 0..<6 where !find("hands later").isHittable { app.swipeDown(velocity: .slow) }; find("hands later").switches.firstMatch.exists ? find("hands later").switches.firstMatch.tap() : find("hands later").tap(); shoot("2 answered")
        let make = find("make order"); XCTAssert(make.isEnabled, find("list open").label); make.tap(); XCTAssert(doors().firstMatch.waitForExistence(timeout: 12)); shoot("3 drawn from the list"); XCTAssertEqual(doors().count, 11)
        doors().element(boundBy: 0).tap(); shoot("4 a door"); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap(); sleep(1); tab("Order"); shoot("5 order")
        reach("workshop").tap(); tap("these are mine"); app.navigationBars.buttons.firstMatch.tap(); sleep(1); app.swipeDown(); XCTAssert(app.staticTexts["Ready"].firstMatch.waitForExistence(timeout: 5)); shoot("6 ready")
    }

    func testHowFastItOpens() { measure(metrics: [XCTApplicationLaunchMetric()]) { start("home") } }
}
