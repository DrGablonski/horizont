import XCTest

/// E2E-Abläufe der macOS-App gegen den Mock-Server (tests/apple/mock_server.py).
final class HorizontUITests: HorizontUITestCase {
	private func button(containing text: String) -> XCUIElement {
		app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR title CONTAINS %@", text, text)).firstMatch
	}

	func testStartZeigtZeitleiste() throws {
		launch()
		// Panel-Köpfe sind auf macOS Buttons mit kombiniertem Label – geprüft
		// wird darum der Inhalt des aufgeklappten Bereichs „Jetzt“.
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
		waitFor(element("Zahnarzt"), "Zeitleiste fehlt")
		waitFor(button(containing: "Neue Aufgabe"), "Button „Neue Aufgabe“ fehlt").click()

		let summary = waitFor(app.textFields["quickadd.summary"], "Dialog „Neue Aufgabe“ öffnet nicht")
		summary.click()
		summary.typeText("Mac-Aufgabe")
		app.buttons["quickadd.save"].click()
		waitForDisappearance(app.buttons["quickadd.save"], "Dialog schließt nach dem Anlegen nicht")

		_ = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "Mac-Aufgabe"
		}
		waitFor(element("Mac-Aufgabe"), "Neue Aufgabe erscheint nicht in der Zeitleiste")
	}

	func testBereicheWechseln() throws {
		launch()
		waitFor(element("Zahnarzt"), "Zeitleiste fehlt")

		waitFor(app.buttons["nav.Workflows"], "Navigationsleiste fehlt").click()
		// Auf macOS ist die Karte ein zusammengefasstes Element
		// („Umzug vorbereiten, 0/2 Schritte, 0 %“), daher über die ID suchen.
		let card = waitFor(element("workflow.wf-umzug"), "Workflow aus den Fixtures fehlt")
		XCTAssertTrue(card.label.hasPrefix("Umzug vorbereiten"),
		              "Workflow-Karte zeigt falschen Titel: \(card.label)")

		app.buttons["nav.Horizont"].click()
		waitFor(element("Zahnarzt"), "Zurück zur Zeitleiste klappt nicht")
	}
}
