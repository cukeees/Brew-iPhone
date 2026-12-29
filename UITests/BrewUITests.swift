import XCTest

// Taps the app like a person does, on the sample library.
final class BrewUITests:XCTestCase {
    private func start(_ more:[String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["-previewLibrary"] + more; app.launch(); return app
    }
    private func shot(_ name:String) { let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func find(_ app:XCUIApplication,_ e:XCUIElement,swipes:Int = 14) { for _ in 0..<swipes where !(e.exists && e.isHittable) { app.swipeUp(velocity:.slow) } }

    /// taps, and waits for what should come. Says so in the log when it needed a second tap
    @discardableResult private func press(_ e:XCUIElement,_ comes:XCUIElement,_ wait:Double = 12) -> Bool {
        let t = Date(); e.tap(); if comes.waitForExistence(timeout:wait) { print("Test Case came after \(String(format:"%.1f",Date().timeIntervalSince(t))) s: \(comes)"); return true }
        shot("Stuck"); print("Test Case SECOND TAP needed: \(comes)"); e.tap(); return comes.waitForExistence(timeout:wait)
    }

    /// drags a handle over another one. The simulator sometimes drops the finger too early, so up to three times
    private func drag(_ a:XCUIElement,over b:XCUIElement) -> Bool {
        sleep(1)
        for n in 1...3 { a.press(forDuration:0.6 + Double(n) * 0.3,thenDragTo:b,withVelocity:.slow,thenHoldForDuration:0.6); sleep(1); if a.frame.minY < b.frame.minY { print("Test Case dragged at try \(n)"); return true } }
        return false
    }

    // (1.2) Signing out for real, against a pretend cukees.com inside the app that answers slowly: a refresh is on its way when
    // the button is pressed. Its answer used to sign you in again.
    func testSignOutStaysSignedOut() {
        continueAfterFailure = false
        let app = XCUIApplication(), base = ["-fakeAccount","-settings","-brewNews","1.2","-brewIntros","NO"]
        app.launchArguments = base + ["-fakeSignedIn"]; app.launch()
        let out = app.buttons["SignOut"].firstMatch
        XCTAssertTrue(out.waitForExistence(timeout:25)); find(app,out,swipes:4); shot("SignOutButton")
        out.tap(); let no = app.buttons["SignOutNo"].firstMatch
        XCTAssertTrue(no.waitForExistence(timeout:15),"the button asks in its own place"); shot("SignOutAsks"); no.tap()
        XCTAssertTrue(out.waitForExistence(timeout:15),"Cancel goes back")
        app.swipeDown(velocity:.fast)   // pull to refresh: the answer takes 2.5 seconds
        find(app,out,swipes:3); out.tap()
        let yes = app.buttons["SignOutYes"].firstMatch; XCTAssertTrue(yes.waitForExistence(timeout:15)); yes.tap()
        let password = app.secureTextFields.firstMatch
        XCTAssertTrue(password.waitForExistence(timeout:15),"signed out at once")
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
        XCTAssertTrue(pen.waitForExistence(timeout:20))
        let line = app.buttons["LyricRow1"].firstMatch
        XCTAssertTrue(press(pen,line)); shot("FixLyrics"); line.tap()
        let field = app.descendants(matching:.any)["LyricField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:15)); let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"hasKeyboardFocus == true"),object:field)
        XCTAssertEqual(XCTWaiter().wait(for:[ready],timeout:20),.completed,"the keyboard comes by itself"); 
        let hint = app.buttons["Continue"].firstMatch; if hint.waitForExistence(timeout:4) { hint.tap(); sleep(1) }   // iOS explains its keyboard the first time
        field.typeText(" tonight"); XCTAssertEqual(field.value as? String,"Leave the light on tonight"); shot("FixLine")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(line.waitForExistence(timeout:15)); XCTAssertEqual(line.label,"Leave the light on tonight")
        app.buttons["WrongLyrics"].tap(); XCTAssertTrue(app.buttons["RemoveLyrics"].waitForExistence(timeout:15)); shot("WrongLyrics")
        app.buttons["RemoveLyrics"].tap(); XCTAssertTrue(app.buttons["Choose a lyric file"].waitForExistence(timeout:15)); shot("LyricsGone")
        app.buttons["LyricUndo"].tap(); XCTAssertTrue(line.waitForExistence(timeout:15)); XCTAssertEqual(line.label,"Leave the light on tonight")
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
        XCTAssertTrue(app.buttons["Select all"].waitForExistence(timeout:15)); app.buttons["Select all"].tap(); shot("Select")
        app.buttons["Play next"].firstMatch.tap(); XCTAssertTrue(app.buttons["Select none"].waitForNonExistence(timeout:15))
    }
    func testProfileEditor() {
        let app = start(["-editProfile"])
        XCTAssertTrue(app.navigationBars["Your profile"].waitForExistence(timeout:20)); shot("ProfileEditor")
        app.swipeUp(); app.swipeUp(); app.swipeUp(); shot("ProfileEditor2")
    }
    func testSoundPresets() {
        let app = start(["-settings"])
        let sound = app.staticTexts["Sound"].firstMatch
        find(app,sound); XCTAssertTrue(sound.exists); app.swipeUp(velocity:.slow); app.buttons["My own"].firstMatch.tap(); XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout:15)); shot("Sound")
    }
    func testRhythmGame() { // (1.1) starts, takes taps, pauses, goes away
        let app = start(["-game"])
        let go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); shot("GameStart"); go.tap()
        let board = app.descendants(matching:.any)["GameBoard"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout:15)); sleep(3)
        for i in 0..<5 { board.coordinate(withNormalizedOffset:CGVector(dx:[0.12,0.62,0.37,0.87][i % 4],dy:0.8)).tap() }
        shot("GamePlay")
        app.buttons["Pause"].firstMatch.tap(); XCTAssertTrue(app.buttons["Keep playing"].waitForExistence(timeout:15)); shot("GamePause")
        app.buttons["Back"].firstMatch.tap(); XCTAssertTrue(board.waitForNonExistence(timeout:15))
    }
    func testRhythmGameResults() { // (1.2) the app plays the song itself, a little late: the results say so, and one tap fixes it
        let app = start(["-game","-gameBot"]), go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); go.tap(); sleep(15); shot("GameFull")
        XCTAssertTrue(app.buttons["Play again"].waitForExistence(timeout:45)); shot("GameEnd")
        let fix = app.buttons["Fix my timing"].firstMatch
        XCTAssertTrue(fix.exists); fix.tap(); XCTAssertTrue(app.staticTexts["Done. It counts from the next round."].waitForExistence(timeout:15)); shot("GameFixed")
        app.buttons["Play again"].firstMatch.tap(); XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout:15))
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
    func testGuessTheSong() { // (1.2) one whole question, and more of the song
        let app = start(["-guess"]), go = app.buttons["Start"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout:20)); shot("Guess")
        let option = app.buttons["GuessOption"].firstMatch
        XCTAssertTrue(press(go,option)); XCTAssertEqual(app.buttons.matching(identifier:"GuessOption").count,4)
        app.buttons["Hear 3 seconds"].firstMatch.tap(); shot("GuessAsk"); option.tap(); sleep(1); shot("GuessTold")
        app.buttons["Next song"].firstMatch.tap(); XCTAssertTrue(app.staticTexts["2 / 10"].waitForExistence(timeout:15))
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(option.waitForNonExistence(timeout:15))
    }
    func testSmartPlaylistAndImport() { // (1.2) make one by a rule, open it, and a playlist from pasted lines
        let app = start(["-library"]); let new = app.buttons["NewSmart"].firstMatch
        find(app,new)
        let name = app.textFields["SmartName"].firstMatch; XCTAssertTrue(press(new,name)); name.tap()
        let hint = app.buttons["Continue"].firstMatch; if hint.waitForExistence(timeout:4) { hint.tap(); sleep(1) }
        name.typeText("Only Simo"); app.textFields["SmartWords"].firstMatch.tap(); app.textFields["SmartWords"].firstMatch.typeText("simo"); sleep(1); shot("Smart")
        app.buttons["Save"].firstMatch.tap()
        let made = app.staticTexts["Only Simo"].firstMatch; XCTAssertTrue(made.waitForExistence(timeout:15)); shot("Library"); made.tap()
        XCTAssertTrue(app.staticTexts["After Hours"].firstMatch.waitForExistence(timeout:15)); shot("SmartOpen"); app.buttons["Back"].firstMatch.tap()
        let bring = app.buttons["ImportList"].firstMatch; find(app,bring); bring.tap()
        let text = app.textViews["ImportText"].firstMatch; XCTAssertTrue(text.waitForExistence(timeout:15)); text.tap(); text.typeText("Bear - Coffee Break\nCookie - Pink Skies\nNobody - Not Mine")
        let found = app.staticTexts["ImportFound"].firstMatch; XCTAssertTrue(found.waitForExistence(timeout:15)); XCTAssertEqual(found.label,"2 of 3 songs found"); shot("Import")
        app.buttons["Create"].firstMatch.tap(); XCTAssertTrue(text.waitForNonExistence(timeout:15))
    }
    func testBeatCorner() { // (1.2) hidden in the speed menu
        let app = start(["-player"]); let speed = app.buttons["Speed"].firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout:20)); app.buttons["Pause"].firstMatch.tap(); XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout:15)) // the test song is 11 seconds long, and the next one stops the metronome
        XCTAssertTrue(press(speed,app.buttons["Beat corner"].firstMatch)); app.buttons["Beat corner"].firstMatch.tap()
        let click = app.buttons["Metronome"].firstMatch; XCTAssertTrue(click.waitForExistence(timeout:15)); sleep(3); shot("BeatCorner")
        click.tap(); let off = app.buttons["Stop the metronome"].firstMatch; XCTAssertTrue(off.waitForExistence(timeout:15)); sleep(1); off.tap(); XCTAssertTrue(click.waitForExistence(timeout:15))
        app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Loop 4'")).firstMatch.tap(); XCTAssertTrue(app.buttons["Stop the loop"].waitForExistence(timeout:15)); shot("BeatLoop"); app.buttons["Stop the loop"].firstMatch.tap()
    }
    func testReorder() { // (1.2) real drags: songs inside a playlist, and the playlists themselves; the new order stays
        let app = start(["-library"])
        app.staticTexts["Late nights"].firstMatch.tap()
        let more = app.buttons["More for this playlist"].firstMatch; XCTAssertTrue(more.waitForExistence(timeout:15)); more.tap(); app.buttons["Reorder songs"].firstMatch.tap()
        func handle(_ n:String) -> XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Reorder' AND label CONTAINS %@",n)).firstMatch }
        let last = handle("Window Seat"), first = handle("Pink Skies"); XCTAssertTrue(last.waitForExistence(timeout:15)); shot("ReorderBefore")
        XCTAssertTrue(drag(last,over:first)); shot("ReorderAfter"); app.buttons["Done"].firstMatch.tap()
        let a = app.staticTexts["Window Seat"].firstMatch, b = app.staticTexts["Pink Skies"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout:15)); sleep(1); XCTAssertLessThan(a.frame.minY,b.frame.minY,"the song moved up"); shot("Reordered")
        app.buttons["Back"].firstMatch.tap(); let lists = app.buttons["OrderLists"].firstMatch; find(app,lists); lists.tap()
        let two = handle("First coffee"); XCTAssertTrue(two.waitForExistence(timeout:15)); XCTAssertTrue(drag(two,over:handle("Late nights"))); shot("ReorderLists"); app.buttons["Done"].firstMatch.tap(); sleep(1)
        let c = app.staticTexts["First coffee"].firstMatch, d = app.staticTexts["Late nights"].firstMatch
        for _ in 0..<4 where !d.isHittable { app.swipeDown() }
        XCTAssertLessThan(c.frame.minY,d.frame.minY,"the playlist moved up")
    }
    func testPad() throws { // (1.2) only on an iPad: both ways up, the sidebar, the player with lyrics beside it
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        var app = start(); XCTAssertTrue(app.buttons["Side-home"].waitForExistence(timeout:20)); sleep(2); shot("Pad-Home")
        XCTAssertTrue(press(app.buttons["Side-library"],app.buttons["OrderLists"].firstMatch)); sleep(1); shot("Pad-Library"); app.buttons["Side-settings"].tap(); sleep(1); shot("Pad-Settings"); app.terminate()
        app = start(["-player"]); sleep(5); shot("Pad-Player"); XCUIDevice.shared.orientation = .portrait; sleep(2); shot("Pad-Player-Up"); app.terminate()
        app = start(["-game"]); XCTAssertTrue(app.buttons["Start"].firstMatch.waitForExistence(timeout:20)); shot("Pad-Game"); app.terminate()
        app = start(); sleep(4); shot("Pad-Home-Up")
    }
    func testLibraryCheckOpensAndCloses() {
        let app = start(["-checkup"])
        XCTAssertTrue(app.navigationBars["Library check"].waitForExistence(timeout:20)); shot("LibraryCheck")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Library check"].waitForNonExistence(timeout:15))
    }
}
