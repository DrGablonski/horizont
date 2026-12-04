import XCTest

/// E2E-Abläufe der iPad-App gegen den Mock-Server (tests/apple/mock_server.py).
final class HorizontiPadUITests: HorizontUITestCase {
	override func setUpWithError() throws {
		try super.setUpWithError()
		// Querformat: Sidebar und Inhalt sind gleichzeitig sichtbar.
		XCUIDevice.shared.orientation = .landscapeLeft
	}

	private func button(containing text: String) -> XCUIElement {
		app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
	}

	func testStartZeigtZeitleiste() throws {
		launch()
		waitFor(element("Jetzt"), "Bereich „Jetzt“ fehlt")
		waitFor(element("Zukunft"), "Bereich „Zukunft“ fehlt")
		waitFor(element("Zahnarzt"), "Heutiger Termin fehlt")
		waitFor(element("Steuererklärung abgeben"), "Heutige Aufgabe fehlt")
		attachScreenshot("Zeitleiste")
	}

	func testAnmeldungMitServerURL() throws {
		launch(loggedIn: false)
		login()
		waitFor(element("Zahnarzt"), "Nach dem Login fehlt die Zeitleiste")
		_ = try waitForMockRequest("POST", pathPrefix: "/api/auth/login")
	}

	func testAufgabeAnlegen() throws {
		launch()
		waitFor(element("Jetzt"), "Zeitleiste fehlt")
		waitFor(button(containing: "Neue Aufgabe"), "Button „Neue Aufgabe“ fehlt").tap()

		let summary = waitFor(app.textFields["quickadd.summary"], "Dialog „Neue Aufgabe“ öffnet nicht")
		summary.tap()
		summary.typeText("iPad-Aufgabe")
		app.buttons["quickadd.save"].tap()
		waitForDisappearance(app.buttons["quickadd.save"], "Dialog schließt nach dem Anlegen nicht")

		_ = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "iPad-Aufgabe"
		}
		waitFor(element("iPad-Aufgabe"), "Neue Aufgabe erscheint nicht in der Zeitleiste")
	}

	func testBereicheWechseln() throws {
		launch()
		waitFor(element("Jetzt"), "Zeitleiste fehlt")

		waitFor(app.buttons["nav.Workflows"], "Sidebar fehlt").tap()
		waitFor(element("Umzug vorbereiten"), "Workflow aus den Fixtures fehlt")

		app.buttons["nav.Archiv"].tap()
		// Monatsraster: der Fixture-Termin zählt als „1 Eintrag“ im neuesten Archivmonat.
		waitFor(element(containing: "1 Eintr"), "Archiv zeigt den Fixture-Termin nicht")

		app.buttons["nav.Einstellungen"].tap()
		waitFor(element("Einstellungen"), "Einstellungen öffnen nicht")

		app.buttons["nav.Horizont"].tap()
		waitFor(element("Zahnarzt"), "Zurück zur Zeitleiste klappt nicht")
	}
}
