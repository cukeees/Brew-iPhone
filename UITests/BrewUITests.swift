import XCTest

// Taps the app like a person does, on the sample library.
final class BrewUITests:XCTestCase {
    private func start(_ more:[String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["-previewLibrary"] + more; app.launch(); return app
    }
    private func shot(_ name:String) { let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func find(_ app:XCUIApplication,_ e:XCUIElement,swipes:Int = 14) { for _ in 0..<swipes where !(e.exists && e.isHittable) { app.swipeUp(velocity:.slow) } }

    // (1.2) Signing out for real, against a pretend cukees.com inside the app that answers slowly: a refresh is on its way when
    // the button is pressed. Its answer used to sign you in again.
    func testSignOutStaysSignedOut() {
        continueAfterFailure = false
        let app = XCUIApplication(), base = ["-fakeAccount","-settings","-brewNews","1.2","-brewIntros","NO"]
        app.launchArguments = base + ["-fakeSignedIn"]; app.launch()
        let out = app.buttons["SignOut"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout:25)); find(app,out,swipes:4); shot("SignOutButton")
        out.tap(); let no = app.buttons["SignOutNo"].firstMatch
        XCTAssertTrue(no.waitForExistence(timeout:2),"the button asks in its own place"); shot("SignOutAsks"); no.tap()
        XCTAssertTrue(out.waitForExistence(timeout:2),"Cancel goes back")
        app.swipeDown(velocity:.fast)   // pull to refresh: the answer takes 2.5 seconds
        find(app,out,swipes:3); out.tap()
        let yes = app.buttons["SignOutYes"].firstMatch; XCTAssertTrue(yes.waitForExistence(timeout:2)); yes.tap()
        let password = app.secureTextFields.firstMatch
        XCTAssertTrue(password.waitForExistence(timeout:2),"signed out at once")
        sleep(8); XCTAssertTrue(password.exists,"and still signed out when the late answer is in"); shot("SignedOut")
        app.terminate(); app.launchArguments = base; app.launch()
        XCTAssertTrue(password.waitForExistence(timeout:20)); sleep(5); XCTAssertTrue(password.exists,"also after closing Brew")
        // and signing in works again
        app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("tester")
        password.tap(); password.typeText("pretend-password")
        app.buttons["SignIn"].firstMatch.tap()
        XCTAssertTrue(password.waitForNonExistence(timeout:12),"signing in works after signing out"); shot("SignedInAgain")
    }
    func testFixLyrics() {
        let app = start(["-player","-lyrics"])
        let pen = app.buttons["FixLyrics"].firstMatch
        XCTAssertTrue(pen.waitForExistence(timeout:20)); pen.tap()
        let line = app.buttons["LyricRow1"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout:5)); shot("FixLyrics"); line.tap()
        let field = app.descendants(matching:.any)["LyricField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:3)); let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"hasKeyboardFocus == true"),object:field)
        XCTAssertEqual(XCTWaiter().wait(for:[ready],timeout:5),.completed,"the keyboard is there at once"); 
        let key = app.keys["t"].firstMatch; XCTAssertTrue(key.waitForExistence(timeout:5)); sleep(1)
        for k in ["space","t","o","n","i","g","h","t"] { app.keys[k].firstMatch.tap() }   // on the iPhone's own keyboard, like a person
        print("error: (not one) the field says: \(field.value ?? "nothing")"); shot("FixLine")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(line.waitForExistence(timeout:3)); XCTAssertEqual(line.label,"Leave the light on tonight")
        app.buttons["WrongLyrics"].tap(); XCTAssertTrue(app.buttons["RemoveLyrics"].waitForExistence(timeout:3)); shot("WrongLyrics")
        app.buttons["RemoveLyrics"].tap(); XCTAssertTrue(app.buttons["Choose a lyric file"].waitForExistence(timeout:3)); shot("LyricsGone")
        app.buttons["LyricUndo"].tap(); XCTAssertTrue(line.waitForExistence(timeout:3)); XCTAssertEqual(line.label,"Leave the light on tonight")
    }
    func testSelfCheck() {
        let app = start(["-selfTest"]), said = app.staticTexts["SelfTest"].firstMatch
        XCTAssertTrue(said.waitForExistence(timeout:20))
        for _ in 0..<40 where said.label == "running" { sleep(1) }
        XCTAssertTrue(said.label.hasPrefix("ok"),said.label); print("error: (not one) self check said: " + said.label)
    }
    func testSelectSongs() {
        let app = start(["-songs"])
        let more = app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'More for'")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout:20)); more.tap()
        app.buttons["Select"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Select all"].waitForExistence(timeout:3)); app.buttons["Select all"].tap(); shot("Select")
        app.buttons["Play next"].firstMatch.tap(); XCTAssertTrue(app.buttons["Select none"].waitForNonExistence(timeout:3))
    }
    func testProfileEditor() {
        let app = start(["-editProfile"])
        XCTAssertTrue(app.navigationBars["Your profile"].waitForExistence(timeout:20)); shot("ProfileEditor")
        app.swipeUp(); app.swipeUp(); app.swipeUp(); shot("ProfileEditor2")
    }
    func testSoundPresets() {
        let app = start(["-settings"])
        let sound = app.staticTexts["Sound"].firstMatch
        find(app,sound); XCTAssertTrue(sound.exists); app.swipeUp(velocity:.slow); app.buttons["My own"].firstMatch.tap(); XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout:3)); shot("Sound")
    }
    func testRhythmGame() { // (1.1) starts, takes taps, pauses, goes away
        let app = start(["-game"])
        let go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); shot("GameStart"); go.tap()
        let board = app.descendants(matching:.any)["GameBoard"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout:5)); sleep(3)
        for i in 0..<5 { board.coordinate(withNormalizedOffset:CGVector(dx:[0.12,0.62,0.37,0.87][i % 4],dy:0.8)).tap() }
        shot("GamePlay")
        app.buttons["Pause"].firstMatch.tap(); XCTAssertTrue(app.buttons["Keep playing"].waitForExistence(timeout:3)); shot("GamePause")
        app.buttons["Back"].firstMatch.tap(); XCTAssertTrue(board.waitForNonExistence(timeout:5))
    }
    func testRhythmGameResults() { // (1.2) the app plays the song itself, a little late: the results say so, and one tap fixes it
        let app = start(["-game","-gameBot"]), go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); go.tap(); sleep(15); shot("GameFull")
        XCTAssertTrue(app.buttons["Play again"].waitForExistence(timeout:45)); shot("GameEnd")
        let fix = app.buttons["Fix my timing"].firstMatch
        XCTAssertTrue(fix.exists); fix.tap(); XCTAssertTrue(app.staticTexts["Done. It counts from the next round."].waitForExistence(timeout:3)); shot("GameFixed")
        app.buttons["Play again"].firstMatch.tap(); XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout:5))
    }
    func testDiscordServer() { // (1.2) in Settings and on the Friends page
        var app = start(["-settings"]); let card = app.descendants(matching:.any)["DiscordServer"].firstMatch
        find(app,card); XCTAssertTrue(card.isHittable); shot("DiscordSettings"); app.terminate()
        continueAfterFailure = false
        app = XCUIApplication(); app.launchArguments = ["-fakeAccount","-fakeSignedIn","-friends","-brewNews","1.2","-brewIntros","NO"]; app.launch()
        XCTAssertTrue(app.staticTexts["Add a friend"].waitForExistence(timeout:30)); shot("Friends")
        let there = app.descendants(matching:.any)["DiscordServer"].firstMatch
        find(app,there,swipes:6); XCTAssertTrue(there.isHittable); shot("DiscordFriends")
    }
    func testLibraryCheckOpensAndCloses() {
        let app = start(["-checkup"])
        XCTAssertTrue(app.navigationBars["Library check"].waitForExistence(timeout:20)); shot("LibraryCheck")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library check"].waitForNonExistence(timeout:5))
    }
}
