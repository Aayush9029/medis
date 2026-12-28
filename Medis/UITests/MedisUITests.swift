import XCTest

/// Needs the sample server: `scripts/sample-server.sh`.
@MainActor
final class MedisUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["MEDIS_UI_TEST"] = "1"
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func field(_ prompt: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == %@", prompt)).firstMatch
    }

    private func connect(port: Int = 6390) {
        app.buttons["New Connection"].firstMatch.click()
        let host = field("localhost or a redis:// address")
        XCTAssertTrue(host.waitForExistence(timeout: 5), app.debugDescription)
        host.click()
        host.typeKey("a", modifierFlags: .command)
        host.typeText("redis://localhost:\(port)")
        snap("01-connection")
        app.buttons["Connect"].click()
        XCTAssertTrue(app.tables["Keys"].waitForExistence(timeout: 10), app.debugDescription)
    }

    private func key(_ name: String) -> XCUIElement {
        app.tables["Keys"].staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR value == %@", name, name + ", ", name)).firstMatch
    }

    private func open(_ name: String) {
        let row = key(name)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "\(name)\n\(app.debugDescription)")
        row.click()
    }

    func testBrowsesEveryType() {
        connect()
        XCTAssertTrue(key("article").waitForExistence(timeout: 10), app.debugDescription)
        snap("02-keys")
        for (index, name) in ["article", "cart", "queue", "tags", "leaderboard", "events", "vectors", "scores", "temperature", "document", "packed"].enumerated() {
            open(name)
            Thread.sleep(forTimeInterval: 0.4)
            snap(String(format: "%02d-%@", index + 3, name))
        }
        open("user")
        snap("14-folder")
        for (index, tab) in ["Console", "Monitor", "Channels", "Configuration"].enumerated() {
            app.typeKey(String(index + 2), modifierFlags: .command)
            if tab == "Console" {
                let field = field("GET user:1")
                XCTAssertTrue(field.waitForExistence(timeout: 3), app.debugDescription)
                field.click()
                field.typeText("HGETALL cart\nZRANGE leaderboard 0 2 WITHSCORES\nNOPE\nHSET")
            }
            Thread.sleep(forTimeInterval: tab == "Monitor" ? 3 : 0.8)
            snap("\(15 + index)-\(tab)")
        }
    }

    func testEditsAndCreatesKeys() {
        connect()
        XCTAssertTrue(key("article").waitForExistence(timeout: 10))
        app.typeKey("n", modifierFlags: [.command, .shift])
        let name = app.sheets.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3), app.debugDescription)
        name.click()
        name.typeText("ui-test")
        snap("20-new-key")
        app.sheets.buttons["OK"].click()
        XCTAssertTrue(key("ui-test").waitForExistence(timeout: 5), app.debugDescription)
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3), app.debugDescription)
        editor.click()
        editor.typeText("hello from the UI test")
        app.typeKey("s", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.6)
        snap("21-saved")
        key("ui-test").click()
        app.typeKey(.delete, modifierFlags: [])
        let delete = app.sheets.buttons.matching(NSPredicate(format: "title BEGINSWITH 'Delete' OR label BEGINSWITH 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3), app.debugDescription)
        snap("22-delete")
        delete.click()
        XCTAssertTrue(key("ui-test").waitForNonExistence(timeout: 3))
    }

    func testShowsSettingsAndAbout() {
        app.typeKey(",", modifierFlags: .command)
        for pane in ["General", "Performance", "About"] {
            let row = app.outlines.staticTexts[pane].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
            row.click()
            Thread.sleep(forTimeInterval: 0.3)
            snap("30-settings-\(pane)")
        }
        app.typeKey("w", modifierFlags: .command)
        app.menuBars.menuBarItems["Medis"].click()
        app.menuItems["About Medis"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.6)
        snap("31-about")
    }

    func testScrollsOneMillionKeys() {
        connect(port: 6391)
        open("feature-flag")
        open("10:user")
        let table = app.tables["Keys"]
        Thread.sleep(forTimeInterval: 0.5)
        snap("40-million")
        let options = XCTMeasureOptions()
        options.iterationCount = 2
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            for _ in 0 ..< 6 { table.scroll(byDeltaX: 0, deltaY: -20000) }
        }
        snap("41-scrolled")
    }
}
