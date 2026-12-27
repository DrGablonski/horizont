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

	func testAnmeldungMitFalschemPasswort() throws {
		launch(loggedIn: false)
		login(password: "falsch")
		waitFor(element(containing: "Das Passwort ist falsch"), "Fehlermeldung fehlt")
		XCTAssertTrue(app.textFields["login.server"].exists)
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

	/// Titelfeld der aufgeklappten Kachel mit diesem Inhalt.
	private func titleField(_ title: String) -> XCUIElement {
		app.descendants(matching: .any)
			.matching(NSPredicate(format: "identifier == 'entry.title' AND value == %@", title))
			.firstMatch
	}

	/// Klappt den Eintrag auf und wartet, bis der Cursor am Titelende steht.
	private func openEntry(_ title: String) {
		waitFor(entry(title), "Eintrag „\(title)“ fehlt").click()
		waitFor(titleField(title), "Kachel zu „\(title)“ fehlt")
		RunLoop.current.run(until: Date().addingTimeInterval(1))
	}

	private func taskUpdates() throws -> [[String: Any]] {
		try mockRequests().filter { $0.method == "PATCH" && $0.path.hasPrefix("/api/tasks/") }.map { $0.body }
	}

	func testTitelInDerListeAendern() throws {
		launch()
		openEntry("Milch kaufen")
		app.typeText(" heute\r")

		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/tasks/") {
			$0["summary"] as? String == "Milch kaufen heute"
		}
		waitFor(entry("Milch kaufen heute"), "Neuer Titel fehlt in der Liste")
		waitForDisappearance(element("entry.title"), "Die Kachel bleibt offen")
	}

	func testEscVerwirftAenderung() throws {
		launch()
		openEntry("Milch kaufen")
		app.typeText(" heute")
		app.typeKey(.escape, modifierFlags: [])

		waitForDisappearance(element("entry.title"), "Die Kachel bleibt offen")
		waitFor(entry("Milch kaufen"), "Alter Titel fehlt")
		XCTAssertTrue(try taskUpdates().isEmpty, "Esc darf nichts speichern")
	}

	func testKlickAufAnderenEintragSpeichert() throws {
		launch()
		openEntry("Milch kaufen")
		app.typeText(" heute")
		entry("Steuererklärung abgeben").click()

		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/tasks/") {
			$0["summary"] as? String == "Milch kaufen heute"
		}
		waitFor(titleField("Steuererklärung abgeben"), "Zweite Kachel fehlt")
		waitFor(entry("Milch kaufen heute"), "Gespeicherter Titel fehlt in der Liste")
		XCTAssertEqual(try taskUpdates().count, 1, "Die Änderung wurde doppelt gesendet")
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
