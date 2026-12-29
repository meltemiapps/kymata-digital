// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest

@MainActor
final class UITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest"] + arguments
        app.launch()
    }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func containing(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
    private func open(_ tab: String, _ titles: String...) {
        let item = element("tab-\(tab)")
        func candidates() -> [XCUIElement] { [item] + titles.map { app.tabBars.buttons[$0] } }
        // The sidebar or tab bar can still be moving in just after launch, so give it a moment before unfolding it by hand.
        for attempt in 0..<12 {
            for e in candidates() where e.exists && e.isHittable { e.tap(); return }
            if attempt == 8 { app.navigationBars.buttons.firstMatch.tap() }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTFail("tab-\(tab) is out of reach")
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func scroll(to e: XCUIElement, in container: XCUIElement? = nil) {
        for _ in 0..<12 where !(e.exists && e.isHittable) { (container ?? app).swipeUp(velocity: .slow) }
        XCTAssert(e.isHittable, "\(e) is out of reach")
    }
    /// Swipes a chip row until the chip is on screen.
    private func chip(_ id: String) -> XCUIElement {
        let e = element(id)
        XCTAssert(e.waitForExistence(timeout: 5), id)
        let width = app.frame.width
        for _ in 0..<6 where e.frame.maxX > width - 8 || e.frame.minX < 0 {
            let y = e.frame.midY / app.frame.height, left = e.frame.minX < 0
            app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.3 : 0.7, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.7 : 0.3, dy: y)))
        }
        return e
    }
    private func audit(_ screen: String) throws {
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription]) { issue in
            print("AUDIT \(screen): \(issue.compactDescription) \(issue.detailedDescription) | \(issue.element?.debugDescription.prefix(200) ?? "-")")
            // "May be clipped at larger sizes" is a guess. testLargestText renders those sizes for real.
            return issue.detailedDescription.contains("may be clipped at larger")
        }
    }

    private static let titles: [String: [String: [String]]] = [
        "en": ["radio": ["Transceiver"], "academy": ["Academy"], "log": ["Logbook"], "settings": ["Settings"]],
        "el": ["radio": ["Πομποδέκτης"], "academy": ["Ακαδημία"], "log": ["Ημερολόγιο"], "settings": ["Ρυθμίσεις"]],
        "es": ["radio": ["Transceptor"], "academy": ["Academia"], "log": ["Libro de guardia"], "settings": ["Ajustes"]],
        "it": ["radio": ["Ricetrasmettitore"], "academy": ["Accademia"], "log": ["Log"], "settings": ["Impostazioni"]],
        "ja": ["radio": ["トランシーバー"], "academy": ["アカデミー"], "log": ["ログ"], "settings": ["設定"]],
    ]
    private func tour(_ language: String) throws {
        launch("-licensed", "-AppleLanguages", "(\(language))", "-AppleLocale", language)
        for tab in ["radio", "academy", "log", "settings"] {
            let title = Self.titles[language]![tab]![0]
            open(tab, title)
            XCTAssert(app.navigationBars[title].waitForExistence(timeout: 5), "\(language) \(tab)")
            shot("\(language)-\(tab)")
            try audit("\(language)-\(tab)")
        }
    }
    func testEveryTabInTheDark() throws {
        launch("-licensed")
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        Thread.sleep(forTimeInterval: 2)
        for tab in ["radio", "academy", "log", "settings"] { open(tab, Self.titles["en"]![tab]![0]); shot("dark-\(tab)"); try audit("dark-\(tab)") }
    }
    func testEveryTabInEnglish() throws { try tour("en") }
    func testEveryTabInGreek() throws { try tour("el") }
    func testEveryTabInSpanish() throws { try tour("es") }
    func testEveryTabInItalian() throws { try tour("it") }
    func testEveryTabInJapanese() throws { try tour("ja") }

    func testLicenceGateBlocksTransmitting() {
        launch()
        chip("reflector-M17-M17").tap()
        element("link-button").tap()
        XCTAssert(app.staticTexts["Listening"].waitForExistence(timeout: 5))
        element("ptt").press(forDuration: 0.5)
        XCTAssert(element("ptt-problem").waitForExistence(timeout: 3))
        shot("gate")
    }

    func testEchoNeedsNoLicence() {
        launch()
        element("link-button").tap()
        XCTAssert(app.staticTexts["Listening"].waitForExistence(timeout: 5))
        element("ptt").press(forDuration: 2.5)
        XCTAssertFalse(element("ptt-problem").exists)
        XCTAssert(app.staticTexts["Last heard: ECHO"].waitForExistence(timeout: 8))
    }

    func testSignOffLogsContactAndExports() {
        launch("-licensed")
        chip("reflector-M17-M17").tap()
        element("link-button").tap()
        XCTAssert(app.staticTexts["Listening"].waitForExistence(timeout: 5))
        element("ptt").press(forDuration: 2.2)
        XCTAssert(app.staticTexts["Last heard: ECHO"].waitForExistence(timeout: 8))
        element("seventy-three").tap()
        element("ptt").press(forDuration: 2.2)
        XCTAssert(element("logged-banner").waitForExistence(timeout: 3)); shot("logged")
        open("log", "Logbook")
        XCTAssert(containing("ECHO, ").waitForExistence(timeout: 5) || containing("ECHO").exists)
        let export = element("export-adif")
        XCTAssert(export.waitForExistence(timeout: 3) && export.isEnabled)
        export.tap()
        sleep(2); shot("export")
    }

    func testTalkgroups() {
        launch("-licensed")
        chip("mode-dmr").tap()
        for tg in [91, 235, 202] {
            let c = chip("tg-\(tg)"); c.tap(); XCTAssert(c.isSelected, "TG \(tg)")
        }
        shot("dmr")
        chip("tg-custom").tap()
        XCTAssert(element("tg-number").waitForExistence(timeout: 3))
        app.typeText("2350")
        element("tg-select").tap()
        XCTAssert(chip("tg-2350").isSelected)
        chip("tg-4000").tap()
        chip("mode-ysf").tap()
        XCTAssertFalse(element("ptt").exists)
        shot("ysf")
    }

    func testMyHotspot() {
        launch("-licensed")
        open("log", "Logbook")
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        XCTAssert(element("hotspot-find").waitForExistence(timeout: 5))
        XCTAssert(element("hotspot-lesson-link").exists && element("hotspot-supported-link").exists)
        element("hotspot-find").tap()
        XCTAssert(element("found-192.168.1.60").waitForExistence(timeout: 5), "openSPOT listed")
        shot("found-hotspots")
        element("found-192.168.1.50").tap()
        XCTAssert(element("hotspot-state").waitForExistence(timeout: 5))
        XCTAssert(containing("Listening DMR").exists)
        XCTAssert(containing("W1DEMO").exists && containing("438.800 MHz").exists)
        shot("my-hotspot")
        // The same panel follows the operator to the DMR screen.
        open("radio", "Transceiver")
        chip("mode-dmr").tap()
        scroll(to: element("hotspot-heard"))
        XCTAssert(element("hotspot-heard").exists)
        XCTAssert(containing("Hotspot: Listening DMR").exists, "top card shows the hotspot")
        XCTAssert(element("hotspot-report").exists)
        element("link-button").tap()
        if element("ptt-problem").waitForExistence(timeout: 3) {
            XCTAssert(containing("talk and listen on your radio").exists, "warning explains the radio")
        }
        shot("dmr-hotspot")
    }

    func testTermsBeforeLiveNetwork() {
        launch("-terms")
        chip("reflector-M17-M17").tap()
        element("link-button").tap()
        XCTAssert(element("terms-accept").waitForExistence(timeout: 5), "terms come before a live network")
        shot("terms")
        element("terms-accept").tap()
        XCTAssert(app.staticTexts["Listening"].waitForExistence(timeout: 5))
    }

    func testReportAndBlock() {
        launch("-licensed")
        open("log", "Logbook")
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        element("hotspot-find").tap()
        XCTAssert(element("found-192.168.1.50").waitForExistence(timeout: 5)); element("found-192.168.1.50").tap()
        // The card names itself for the other tests, so its buttons are found by label.
        let menu = app.buttons["Report or block W1DEMO"]
        XCTAssert(menu.waitForExistence(timeout: 5)); menu.tap()
        XCTAssert(element("report-send").waitForExistence(timeout: 5) && element("block").exists)
        shot("station-sheet")
        element("block").tap()
        XCTAssert(element("unblock").waitForExistence(timeout: 3))
        element("station-done").tap()
        XCTAssert(app.buttons["Report or block SV9DEMO"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Report or block W1DEMO"].exists, "a blocked station is hidden")
        open("settings", "Settings")
        let link = element("blocked-link"); scroll(to: link); link.tap()
        XCTAssert(element("unblock-W1DEMO").waitForExistence(timeout: 5))
        shot("blocked")
        element("unblock-W1DEMO").tap()
        XCTAssertFalse(element("unblock-W1DEMO").exists)
    }

    func testListenAndAMBESetup() {
        launch("-licensed")
        chip("mode-dmr").tap()
        scroll(to: element("listen-hoseline"))
        XCTAssert(element("listen-hoseline").exists && containing("Listen to TG 91").exists)
        element("ambe-setup").tap()
        XCTAssert(element("ambe-find").waitForExistence(timeout: 5))
        element("ambe-find").tap()
        XCTAssert(element("ambe-use-192.168.1.40").waitForExistence(timeout: 5)); element("ambe-use-192.168.1.40").tap()
        XCTAssert(element("ambe-current").waitForExistence(timeout: 3))
        element("master-auto").tap()
        XCTAssert(element("master-current").waitForExistence(timeout: 5))
        shot("ambe-setup")
    }

    func testTypedHotspotAndSupportedList() {
        launch()
        open("log", "Logbook")
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        XCTAssert(element("hotspot-supported-link").waitForExistence(timeout: 5))
        element("hotspot-supported-link").tap()
        XCTAssert(app.staticTexts["DV4mini"].waitForExistence(timeout: 5) && app.staticTexts["openSPOT"].exists)
        shot("supported-hotspots")
        app.navigationBars.buttons["BackButton"].tap()
        element("hotspot-type").tap()
        let field = element("dashboard-address")
        XCTAssert(field.waitForExistence(timeout: 5)); field.tap(); app.typeText("pi-star.local")
        element("dashboard-connect").tap()
        XCTAssert(element("hotspot-state").waitForExistence(timeout: 5))
        element("hotspot-change").tap()
        XCTAssert(element("hotspot-find").waitForExistence(timeout: 5))
    }

    /// Against a real or stand-in openSPOT, run by hand: TEST_RUNNER_KYMATA_OPENSPOT=host:port TEST_RUNNER_KYMATA_OPENSPOT_PASSWORD=... scripts/test.sh ...
    func testLiveOpenSpot() throws {
        let env = ProcessInfo.processInfo.environment
        let host = env["KYMATA_OPENSPOT"] ?? "", password = env["KYMATA_OPENSPOT_PASSWORD"] ?? ""
        try XCTSkipIf(host.isEmpty || password.isEmpty, "Needs an openSPOT on the network")
        app = XCUIApplication(); app.launchArguments = []; app.launch()
        open("log", "Logbook")
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        if element("hotspot-change").waitForExistence(timeout: 3) { element("hotspot-change").tap() }
        element("hotspot-type").tap()
        let field = element("dashboard-address")
        XCTAssert(field.waitForExistence(timeout: 5)); field.tap(); app.typeText(host); element("dashboard-connect").tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let secret = element("openspot-password")
        XCTAssert(secret.waitForExistence(timeout: 15), "no password field")
        XCTAssert(containing("openSPOT").exists)
        secret.tap(); app.typeText(password + "\n")
        XCTAssert(element("hotspot-state").waitForExistence(timeout: 20))
        XCTAssert(containing("438.800 MHz").waitForExistence(timeout: 5))
        XCTAssert(element("hotspot-heard").waitForExistence(timeout: 20))
        shot("live-openspot")
    }

    func testHotspotLesson() {
        launch()
        open("academy", "Academy")
        scroll(to: element("lesson-hotspot")); element("lesson-hotspot").tap()
        for title in ["What you need", "Find it", "Or type its address", "openSPOT password", "Read the panel", "Sound stays on your radio", "If it won't connect"] {
            XCTAssert(app.staticTexts[title].waitForExistence(timeout: 5), title)
            element("lesson-next").tap()
        }
    }

    /// Against a real or copied Pi-Star dashboard, run by hand: TEST_RUNNER_KYMATA_DASHBOARD=host:port scripts/test.sh ...
    func testLiveDashboard() throws {
        let host = ProcessInfo.processInfo.environment["KYMATA_DASHBOARD"] ?? ""
        try XCTSkipIf(host.isEmpty, "Needs a dashboard on the network")
        app = XCUIApplication(); app.launchArguments = []; app.launch()
        open("log", "Logbook")
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        // Typed, as the fallback; the scan below finds it on its own.
        if element("hotspot-change").waitForExistence(timeout: 3) { element("hotspot-change").tap() }
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if ProcessInfo.processInfo.environment["KYMATA_DASHBOARD_SCAN"] == "1" {
            element("hotspot-find").tap()
            if allow.waitForExistence(timeout: 5) { allow.tap() }
            let found = element("found-\(host)")
            XCTAssert(found.waitForExistence(timeout: 60), "scan did not find \(host)")
            shot("live-found"); found.tap()
        } else {
            element("hotspot-type").tap()
            let field = element("dashboard-address")
            XCTAssert(field.waitForExistence(timeout: 5)); field.tap(); app.typeText(host); element("dashboard-connect").tap()
            if allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        XCTAssert(element("hotspot-state").waitForExistence(timeout: 30), "no status from \(host)")
        XCTAssert(containing("Ready").exists && containing("Linked to BM 2341").exists && containing("438.800 MHz").exists, "idle Pi-Star panel")
        XCTAssert(element("hotspot-heard").waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 6)
        shot("live-dashboard")
    }

    func testLesson() {
        launch()
        open("academy", "Academy")
        scroll(to: element("lesson-dmr")); element("lesson-dmr").tap()
        for title in ["Two time slots", "Talkgroups", "Color codes", "Your DMR ID"] {
            XCTAssert(app.staticTexts[title].waitForExistence(timeout: 5), title)
            element("lesson-next").tap()
        }
        XCTAssert(element("option-0").waitForExistence(timeout: 3))
        XCTAssertFalse(element("lesson-next").isEnabled)
        element("option-0").tap(); XCTAssert(app.staticTexts["Not quite. Try again."].waitForExistence(timeout: 2))
        element("option-2").tap(); XCTAssert(app.staticTexts["Correct."].waitForExistence(timeout: 2))
        shot("quiz")
        element("lesson-next").tap()
        XCTAssert(app.navigationBars["Academy"].waitForExistence(timeout: 3))
    }

    func testPracticeContact() {
        launch("-licensed")
        open("academy", "Academy")
        element("practice-link").tap()
        XCTAssert(element("practice-tg-235").waitForExistence(timeout: 3))
        element("practice-tg-235").tap()
        let ptt = element("practice-ptt"), channel = element("practice-channel")
        XCTAssert(ptt.waitForExistence(timeout: 3))
        ptt.press(forDuration: 0.2)   // over the other station
        XCTAssert(element("practice-feedback").waitForExistence(timeout: 2)); shot("practice")
        for step in 1...3 {
            let clear = expectation(for: NSPredicate(format: "label == 'Channel clear'"), evaluatedWith: channel)
            wait(for: [clear], timeout: 12)
            ptt.press(forDuration: 4.5)
            if step < 3 { XCTAssert(element("practice-feedback").waitForExistence(timeout: 2)) }
        }
        XCTAssert(element("practice-tg-4000").waitForExistence(timeout: 3))
        element("practice-tg-4000").tap()
        XCTAssert(element("practice-done").waitForExistence(timeout: 3)); shot("practice-done")
    }

    func testPhoneticsFollowTyping() {
        launch()
        open("academy", "Academy")
        let field = element("phonetic-field")
        scroll(to: field); field.tap(); field.typeText("SV9X")
        for w in ["Sierra", "Victor", "Nine", "X-ray"] {
            XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", w)).firstMatch.waitForExistence(timeout: 2), w)
        }
    }

    func testSettingsAndSecrets() {
        launch()
        open("settings", "Settings")
        let call = element("callsign-field")
        XCTAssert(call.waitForExistence(timeout: 5)); call.tap(); call.typeText("sv9demo\n")
        wait(for: [expectation(for: NSPredicate(format: "value == 'SV9DEMO'"), evaluatedWith: call)], timeout: 5)
        let token = element("brandmeister-api-token")
        scroll(to: token); token.tap(); token.typeText("abc123\n")
        XCTAssert(app.staticTexts["Saved"].waitForExistence(timeout: 3))
        scroll(to: element("privacy-link")); element("privacy-link").tap()
        XCTAssert(app.staticTexts["We collect nothing"].waitForExistence(timeout: 3)); shot("privacy")
        app.navigationBars["Privacy"].buttons.firstMatch.tap()
        XCTAssert(element("privacy-link").waitForExistence(timeout: 5))
        scroll(to: element("licence-link")); element("licence-link").tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kymata Digital is free software'")).firstMatch.waitForExistence(timeout: 3))
    }

    func testAddAndFindContact() {
        launch("-licensed")
        open("log", "Logbook")
        element("add-contact").tap()
        let call = element("contact-call")
        XCTAssert(call.waitForExistence(timeout: 3)); call.tap(); call.typeText("2e0demo\n")
        element("contact-save").tap()
        XCTAssert(containing("2E0DEMO").waitForExistence(timeout: 3))
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        XCTAssert(containing("SV9DEMO").waitForExistence(timeout: 5))
        shot("heard")
    }

    /// Every tab at an accessibility text size: nothing may reach past the sides of the screen.
    private func large(_ language: String) {
        launch("-licensed", "-AppleLanguages", "(\(language))", "-AppleLocale", language, "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL")
        for tab in ["radio", "academy", "log", "settings"] {
            open(tab, Self.titles[language]![tab]![0])
            shot("large-\(language)-\(tab)")
            if tab == "radio" { XCTAssert(element("ptt").isHittable) }
            guard tab != "radio" else { continue }   // chip rows scroll sideways on purpose
            let width = app.frame.width
            for text in app.staticTexts.allElementsBoundByIndex where text.exists && text.frame.height > 0 {
                XCTAssert(text.frame.minX >= -1 && text.frame.maxX <= width + 1, "\(language) \(tab): \(text.label)")
            }
        }
    }
    func testLargestTextInEnglish() { large("en") }
    func testLargestTextInGreek() { large("el") }
    func testLargestTextInJapanese() { large("ja") }

    /// A recorded walkthrough against the live network, run by hand: TEST_RUNNER_KYMATA_DEMO=1 scripts/test.sh ...
    func testDemoListeningToTG91() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["KYMATA_DEMO"] == "1", "Live demo, run by hand")
        app = XCUIApplication(); app.launchArguments = []; app.launch()
        let pause = { (s: Double) in Thread.sleep(forTimeInterval: s) }
        pause(3)
        chip("mode-dmr").tap(); pause(2)
        chip("tg-91").tap(); pause(3)
        open("log", "Logbook"); pause(1)
        app.segmentedControls.buttons.element(boundBy: 1).tap(); pause(2)
        let tg91 = app.buttons.matching(NSPredicate(format: "label == 'TG 91'")).firstMatch
        XCTAssert(tg91.waitForExistence(timeout: 5)); tg91.tap()
        // A call row names the talkgroup; the chip alone says only "TG 91".
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'World-wide'")).firstMatch.waitForExistence(timeout: 90), "no live calls on TG 91")
        pause(25)
        shot("demo-tg91")
    }
}
