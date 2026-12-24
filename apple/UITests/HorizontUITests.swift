import XCTest

/// E2E-Abläufe der macOS-App gegen den Mock-Server (tests/apple/mock_server.py).
final class HorizontUITests: HorizontUITestCase {
	/// Eintrag der Startseite. Titel und Zeit sind ein Element („Zahnarzt, Beginn 10:00“).
	private func entry(_ title: String) -> XCUIElement {
		app.descendants(matching: .any)
			.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ", "))
			.firstMatch
	}

	func testStartZeigtZeitleiste() throws {
		launch()
		waitFor(entry("Zahnarzt"), "Heutiger Termin fehlt")
		waitFor(entry("Steuererklärung abgeben"), "Heutige Aufgabe fehlt")
		attachScreenshot("Zeitleiste")
	}

	func testAnmeldungMitServerURL() throws {
		launch(loggedIn: false)
		login()
		waitFor(entry("Zahnarzt"), "Nach dem Login fehlt die Zeitleiste")
		_ = try waitForMockRequest("POST", pathPrefix: "/api/auth/login")
	}

	func testAufgabeAnlegen() throws {
		launch()
		waitFor(entry("Zahnarzt"), "Zeitleiste fehlt")
		let composer = waitFor(app.textFields["home.composer"], "Eingabezeile fehlt")
		composer.click()
		composer.typeText("Mac-Aufgabe\r")

		_ = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "Mac-Aufgabe"
		}
		waitFor(entry("Mac-Aufgabe"), "Neue Aufgabe erscheint nicht in der Zeitleiste")
	}

	func testBereicheWechseln() throws {
		launch()
		waitFor(entry("Zahnarzt"), "Zeitleiste fehlt")

		waitFor(app.buttons["nav.Workflows"], "Navigationsleiste fehlt").click()
		// Auf macOS ist die Karte ein zusammengefasstes Element
		// („Umzug vorbereiten, 0 von 2 erledigt“), daher über die ID suchen.
		let card = waitFor(element("workflow.wf-umzug"), "Workflow aus den Fixtures fehlt")
		XCTAssertTrue(card.label.hasPrefix("Umzug vorbereiten"),
		              "Workflow-Karte zeigt falschen Titel: \(card.label)")

		app.buttons["nav.Horizont"].click()
		waitFor(entry("Zahnarzt"), "Zurück zur Zeitleiste klappt nicht")
	}
}
