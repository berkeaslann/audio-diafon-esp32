import XCTest

/// Uses the app against the real server code and a fake intercom: node server.test.js --interactive (scripts/end-to-end.sh).
/// Never touches the real door or a real phone.
final class EndToEnd: XCTestCase {
    private let server = "http://127.0.0.1:3111/api/diafon/", lineURL = "http://127.0.0.1:3114/"
    private let key = ProcessInfo.processInfo.environment["DIAFON_KEY"] ?? ""
    private lazy var app: XCUIApplication = { let a = XCUIApplication(); a.launchEnvironment = ["DIAFON_URL": "http://127.0.0.1:3111", "DIAFON_FAKE_MIC": "1"]; return a }()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    private func request(_ u: String, _ body: [String: String]? = nil) -> [String: Any] {
        var r = URLRequest(url: URL(string: u)!); r.timeoutInterval = 10
        if let body { r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try? JSONEncoder().encode(body) }
        r.setValue(key, forHTTPHeaderField: "X-Diafon-Device")
        var s = [String: Any](); let b = expectation(description: "request")
        URLSession.shared.dataTask(with: r) { d, _, _ in if let d { s = (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:] }; b.fulfill() }.resume()
        wait(for: [b], timeout: 12); return s
    }
    private func line(_ m: String) { _ = request(lineURL + m.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!) }
    private func photo(_ name: String) {
        let e = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .medium); e.name = name; e.lifetime = .keepAlways; add(e)
    }
    private func expect(_ e: XCUIElement, _ seconds: TimeInterval = 8, _ note: String = "") { let v = e.waitForExistence(timeout: seconds); if !v { photo("FAILED") }; XCTAssertTrue(v, "missing: \(e) \(note)") }

    func test1Setup() {
        app.launchEnvironment["DIAFON_RESET"] = "1"; app.launch()   // the pairing key survives deleting the app
        let code = request(server + "code", [:])["code"] as? String ?? ""
        XCTAssertEqual(code.count, 6, "no code from the server")
        let name = app.textFields["Bu telefonun adı"]; expect(name)
        name.tap(); name.press(forDuration: 1.2)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() } else if app.menuItems["Tümünü Seç"].exists { app.menuItems["Tümünü Seç"].tap() }
        name.typeText(XCUIKeyboardKey.delete.rawValue + "Ali iPhone")
        let k = app.textFields["6 haneli kod"]; k.tap(); k.typeText(code); photo("setup")
        app.buttons["Eşleştir"].tap()
        expect(app.staticTexts["İki izin gerekiyor"]); app.buttons["Devam"].tap()
        for _ in 0..<2 { let i = springboard.alerts.buttons.element(boundBy: 1); if i.waitForExistence(timeout: 6) { photo("permission"); i.tap() } }
        expect(app.staticTexts["Kapı sakin"]); expect(app.staticTexts["Bağlı"])
    }

    /// Delete the app first (sh scripts/end-to-end.sh clean testACodeFromSafari): a phone Safari already knows pairs the app without typing a code.
    func testACodeFromSafari() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        let code = request(server + "code", [:])["code"] as? String ?? ""
        safari.launch(); safari.open(URL(string: "http://127.0.0.1:3111/diafon/?t=\(code)#code=\(code)&name=Ali%20iPhone")!)
        let pairButton = safari.webViews.buttons["Eşleştir"]; if pairButton.waitForExistence(timeout: 8) { pairButton.tap() }; expect(safari.webViews.staticTexts["Bu cihaz: Ali iPhone"], 8); photo("safari-1")
        app.launchEnvironment["DIAFON_RESET"] = "1"; app.launch(); expect(app.buttons["Kodu Safari'den al"]); app.buttons["Kodu Safari'den al"].tap()
        let open = safari.webViews.links["Diafon uygulamasını aç"]; expect(open, 12, "address: \(safari.textFields.allElementsBoundByIndex.map { "\($0.label)=\($0.value ?? "")" })"); sleep(1); photo("safari-2"); open.tap()
        for x in [safari.buttons["Open"], springboard.buttons["Open"]] where x.waitForExistence(timeout: 3) { x.tap(); break }
        expect(app.staticTexts["İki izin gerekiyor"], 12); photo("safari-3")
    }

    func test2HoldToOpen() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        let d = app.buttons["Basılı tut, kapıyı aç"]; expect(d)
        d.tap(); XCTAssertFalse(app.staticTexts["Kapı açıldı"].waitForExistence(timeout: 1.5), "a single tap must not open the door")
        d.press(forDuration: 1.1)
        expect(app.staticTexts["Kapı açıldı"].firstMatch); photo("door-opened")
    }

    func test91OpenWhenTheBellRings() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        app.buttons["Zil çalınca aç"].tap(); expect(app.staticTexts["Zil çalınca açılacak"]); photo("waiting")
        app.buttons["+10 dk"].tap(); app.buttons["İptal"].tap(); expect(app.buttons["Zil çalınca aç"]); expect(app.staticTexts["Kapı sakin"])
        line("2129002AUDIOAS16"); expect(app.staticTexts["Güvenlik arıyor"]); app.buttons["Cevapla"].tap()   // from the conversation with the guard
        expect(app.buttons["Zil çalınca aç"]); sleep(1); app.buttons["Zil çalınca aç"].tap(); expect(app.buttons["Zilde açılacak"]); photo("waiting-security")
        app.buttons["Kapat"].tap(); line("C212"); expect(app.staticTexts["Zil çalınca açılacak"])
        line("2121=11AUDIOAS21"); expect(app.staticTexts["Kapı açıldı"].firstMatch); XCTAssertFalse(app.staticTexts["Kapı çalıyor"].exists); photo("opened-by-itself")
        expect(app.buttons["Zil çalınca aç"])
        line("2121=11AUDIOAS21"); expect(app.staticTexts["Kapı çalıyor"], 8, "the second bell must ring"); line("C212"); expect(app.staticTexts["Kapı sakin"])
    }

    /// The "Kapıyı aç" control: add it to Control Center like a person would, then open the door with one tap.
    func test92Control() {
        app.launch(); expect(app.staticTexts["Bağlı"]); XCUIDevice.shared.press(.home)
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { springboard.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        at(0.95, 0).press(forDuration: 0.1, thenDragTo: at(0.9, 0.6)); sleep(1)
        let control = springboard.buttons["Kapıyı aç"].firstMatch
        if !control.waitForExistence(timeout: 2) {
            at(0.5, 0.93).press(forDuration: 1.5); let add = springboard.buttons["Add a Control"].firstMatch; expect(add); add.tap()
            let search = springboard.searchFields.firstMatch; expect(search); search.tap(); search.typeText("Diafon"); sleep(2); photo("control-gallery")
            expect(control); control.tap(); sleep(2); photo("control-added"); at(0.5, 0.75).tap(); sleep(1)
        }
        photo("control"); control.tap(); photo("control-tapped")
        expect(springboard.staticTexts["Kapı açıldı"].firstMatch, 12); photo("control-opened")
    }

    /// The action works inside a shortcut of one's own, which is also what makes a plain "Hey Siri, kapıyı aç" possible. The ready-made
    /// App Shortcut only runs on a real phone: "Couldn't find AppShortcutsProvider", https://developer.apple.com/forums/thread/836585
    func test93Shortcut() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        let s = XCUIApplication(bundleIdentifier: "com.apple.shortcuts"); s.launch(); expect(s.staticTexts["Kapıyı aç"].firstMatch)
        XCTAssertFalse(s.staticTexts["Zil çalınca aç"].exists, "only the door belongs to Siri")
        s.buttons["Create Shortcut"].firstMatch.tap()
        let f = s.searchFields.firstMatch; expect(f); f.tap(); f.typeText("Kapıyı"); let action = s.cells["Kapıyı aç"].firstMatch; expect(action); action.tap()
        let run = s.buttons["play"].firstMatch, opened = s.staticTexts["Kapı açıldı"].firstMatch, onBanner = springboard.staticTexts["Kapı açıldı"].firstMatch
        expect(run); run.tap(); XCTAssertTrue(opened.waitForExistence(timeout: 10) || onBanner.exists, "no answer from the action"); photo("shortcut-quiet")
        for x in ["Done", "Bitti"] { for a in [s, springboard] where a.buttons[x].exists { a.buttons[x].tap() } }
        sleep(4); line("2121=11AUDIOAS21"); sleep(2); expect(run); run.tap(); sleep(4); photo("shortcut-ringing")
        XCTAssertTrue(springboard.staticTexts["Kapı açıldı"].firstMatch.exists || s.staticTexts["Kapı açıldı"].firstMatch.exists, "the ringing bell was not answered")
    }

    /// Every part of a button must react, not only its text.
    func test9WholeButtonReacts() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        var dead = [String]()
        for (x, y) in [(0.5, 0.5), (0.05, 0.5), (0.2, 0.5), (0.95, 0.5), (0.5, 0.1)] {
            let b = app.buttons["Dışarıyı dinle"]; expect(b)
            b.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
            if app.buttons["Kapat"].waitForExistence(timeout: 3) { app.buttons["Kapat"].tap(); expect(app.staticTexts["Kapı sakin"]) } else { dead.append("\(x),\(y)") }
        }
        XCTAssertEqual(dead, [], "tapping here does nothing")
    }

    func test3BellScreen() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        line("2121=11AUDIOAS21"); expect(app.staticTexts["Kapı çalıyor"]); photo("bell")
        app.buttons["Cevapla"].tap()
        let m = app.buttons["Konuş"]; expect(m); sleep(2); photo("listening")
        m.press(forDuration: 1.6); photo("after-talking")
        app.buttons["Kapıyı aç"].tap(); expect(app.staticTexts["Kapı açıldı"].firstMatch); photo("opened-in-conversation")   // the conversation screen goes away by itself when the line closes
    }

    func test4SecurityScreen() {
        app.launch(); expect(app.staticTexts["Bağlı"])
        line("2129002AUDIOAS16"); expect(app.staticTexts["Güvenlik arıyor"]); XCTAssertFalse(app.buttons["Kapıyı aç"].exists)
        app.buttons["Cevapla"].tap(); expect(app.staticTexts["Güvenlik"])
        app.buttons["Kapat"].tap(); line("C212"); expect(app.staticTexts["Kapı sakin"])
        app.buttons["Son olaylar"].firstMatch.tap(); expect(app.staticTexts["Güvenlik aradı"].firstMatch); photo("history")
    }

    func test7SettingsAndTest() {
        app.launch(); expect(app.staticTexts["Bağlı"]); sleep(2)
        app.buttons["Ayarlar"].firstMatch.tap(); expect(app.buttons["Cihaz ekle"]); sleep(1); photo("settings")
        app.buttons["Cihaz ekle"].tap(); expect(app.staticTexts["Yeni cihazda bu kodu yaz"]); sleep(1); photo("code"); app.buttons["Tamam"].tap(); sleep(1)
        app.buttons["Zili dene"].tap(); expect(app.staticTexts["Kapı çalıyor"], 9); photo("test-bell")
        app.buttons["Kapıyı aç"].tap(); expect(app.staticTexts["Kapı açıldı"].firstMatch); photo("test-opened")
    }

    func test8TestDuration() {   // a test lasts 15 s on the test server
        app.launch(); expect(app.staticTexts["Bağlı"]); sleep(2)
        app.buttons["Ayarlar"].firstMatch.tap(); app.buttons["Zili dene"].tap(); expect(app.staticTexts["Kapı çalıyor"], 9)
        app.buttons["Cevapla"].tap(); let m = app.buttons["Konuş"]; expect(m); sleep(1); m.press(forDuration: 1.2)
        expect(app.staticTexts["Deneme bitti"], 18); expect(app.staticTexts["Kapı sakin"]); photo("test-over")
    }

    func test6HomeScreen() {
        app.launch(); expect(app.staticTexts["Bağlı"]); XCUIDevice.shared.press(.home); sleep(3)
        line("2121=11AUDIOAS21"); usleep(1_300_000); photo("home-1"); sleep(2); photo("home-2"); sleep(6); photo("home-3")
        line("C212"); sleep(2); photo("home-4")
    }

    func test5LockScreen() {
        app.launch(); expect(app.staticTexts["Bağlı"]); sleep(3)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); sleep(1)
        line("2121=11AUDIOAS21"); sleep(1); photo("lock-0"); sleep(1); photo("lock-1")
        let allow = springboard.buttons["Allow"].firstMatch; if allow.waitForExistence(timeout: 1) { allow.tap() }
        sleep(6); photo("lock-2")
        let open = springboard.buttons["Kapıyı aç"].firstMatch
        if open.waitForExistence(timeout: 3) { open.tap(); sleep(2); photo("lock-3-opened") }
        line("C212"); sleep(1); XCUIDevice.shared.press(.home)
    }
}
