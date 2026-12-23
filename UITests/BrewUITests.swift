import XCTest

// Taps the app like a person does, on the sample library. The first test is the sign-out bug of version 1.0: the question
// has to appear the moment the button is pressed, every time, without refreshing anything.
final class BrewUITests:XCTestCase {
    private func start(_ more:[String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["-previewLibrary"] + more; app.launch(); return app
    }
    private func shot(_ name:String) { let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func find(_ app:XCUIApplication,_ e:XCUIElement,swipes:Int = 14) { for _ in 0..<swipes where !(e.exists && e.isHittable) { app.swipeUp(velocity:.slow) } }

    func testSignOutQuestionAppearsAtOnce() {
        let app = start(["-settings"])
        let out = app.buttons.matching(NSPredicate(format:"label == 'Sign out' OR label == 'Leave the samples'")).firstMatch
        XCTAssertTrue(out.waitForExistence(timeout:20)); find(app,out,swipes:4)
        for round in 1...3 {
            out.tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:2),"the question appears (round \(round))")
            if round == 1 { shot("SignOutQuestion") }
            app.alerts.firstMatch.buttons["Cancel"].tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout:3),"and goes away again")
        }
    }
    func testSoundPresets() {
        let app = start(["-settings"])
        let sound = app.staticTexts["Sound"].firstMatch
        find(app,sound); XCTAssertTrue(sound.exists); app.swipeUp(velocity:.slow); shot("Sound")
    }
    func testRhythmGame() { // (1.1) starts, takes taps, pauses, goes away
        let app = start(["-game"])
        let go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); shot("GameStart"); go.tap()
        let board = app.descendants(matching:.any)["GameBoard"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout:5)); sleep(3)
        for i in 0..<14 { board.coordinate(withNormalizedOffset:CGVector(dx:[0.12,0.62,0.37,0.87][i % 4],dy:0.8)).tap() }
        shot("GamePlay")
        app.buttons["Pause"].firstMatch.tap(); XCTAssertTrue(app.buttons["Keep playing"].waitForExistence(timeout:3)); shot("GamePause")
        app.buttons["Back"].firstMatch.tap(); XCTAssertTrue(board.waitForNonExistence(timeout:5))
    }
    func testLibraryCheckOpensAndCloses() {
        let app = start(["-checkup"])
        XCTAssertTrue(app.navigationBars["Library check"].waitForExistence(timeout:20)); shot("LibraryCheck")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library check"].waitForNonExistence(timeout:5))
    }
}
