import XCTest

/// E2E-Abläufe der iPhone-App gegen den Mock-Server (tests/apple/mock_server.py).
final class HorizontiPhoneUITests: HorizontUITestCase {
	/// Tab der nativen Tab-Bar (Fallback: beliebiger Button mit dem Namen).
	private func tab(_ name: String) -> XCUIElement {
		let item = app.tabBars.buttons[name]
		return item.exists ? item : app.buttons[name].firstMatch
	}

	/// Wischt die Liste nach oben, bis `element` sichtbar wird.
	private func scrollTo(_ element: XCUIElement, _ message: String,
	                      file: StaticString = #filePath, line: UInt = #line) {
		for _ in 0..<6 where !(element.exists && element.isHittable) {
			app.collectionViews.firstMatch.swipeUp(velocity: .slow)
		}
		XCTAssertTrue(element.waitForExistence(timeout: 5), message, file: file, line: line)
	}

	/// Start mit gespeicherter Server-URL: Zeitleiste mit allen drei Bereichen.
	func testStartZeigtZeitleiste() throws {
		launch()
		waitFor(element("Jetzt"), "Bereich „Jetzt“ fehlt")
		waitFor(element("Vergangenheit"), "Bereich „Vergangenheit“ fehlt")
		// „Jetzt“ ist aufgeklappt: heutiger Termin + Aufgabe aus den Fixtures.
		waitFor(app.staticTexts["Zahnarzt"], "Heutiger Termin fehlt")
		waitFor(app.staticTexts["Steuererklärung abgeben"], "Heutige Aufgabe fehlt")
		attachScreenshot("Zeitleiste")
		// Die Liste ist lazy: weiter unten liegende Zeilen erst nach dem Scrollen.
		scrollTo(app.staticTexts["Team-Meeting"], "Termin von morgen fehlt")
		scrollTo(element("Zukunft"), "Bereich „Zukunft“ fehlt")
	}

	/// Frischer Start ohne Server: Login-Maske → Anmeldung → Zeitleiste.
	func testAnmeldungMitServerURL() throws {
		launch(loggedIn: false)
		login()
		waitFor(app.staticTexts["Zahnarzt"], "Nach dem Login fehlt die Zeitleiste")
		let body = try waitForMockRequest("POST", pathPrefix: "/api/auth/login")
		XCTAssertEqual(body["username"] as? String, "demo")
	}

	/// Falsches Passwort: Fehlermeldung, die App bleibt auf dem Login.
	func testAnmeldungMitFalschemPasswort() throws {
		launch(loggedIn: false)
		login(password: "falsch")
		waitFor(element(containing: "Das Passwort ist falsch"), "Fehlermeldung fehlt")
		XCTAssertTrue(app.textFields["login.server"].exists)
	}

	/// Schnell-Eingabe → Editor → Speichern legt die Aufgabe an.
	func testAufgabeAnlegen() throws {
		launch()
		// Erst tippen, wenn die Zeitleiste geladen ist – sonst verschluckt das
		// Neuzeichnen beim Laden Tastenanschläge („E2“ statt „E2E-Aufgabe“).
		waitFor(app.staticTexts["Zahnarzt"], "Zeitleiste fehlt")
		let composer = waitFor(app.textFields["home.composer"], "Schnell-Eingabe fehlt")
		composer.tap()
		composer.typeText("E2E-Aufgabe")
		XCTAssertEqual(composer.value as? String, "E2E-Aufgabe")
		// Return öffnet den vollen Editor mit dem übernommenen Text.
		composer.typeText("\n")

		let save = waitFor(app.buttons["quickadd.save"], "Editor „Neue Aufgabe“ öffnet nicht")
		let summary = app.textFields["quickadd.summary"]
		XCTAssertEqual(summary.value as? String, "E2E-Aufgabe", "Text aus der Schnell-Eingabe fehlt")
		if save.isHittable {
			save.tap()
		} else {
			// Tastatur verdeckt den Button: Return im Titelfeld speichert ebenfalls.
			app.textFields["quickadd.summary"].typeText("\n")
		}
		waitForDisappearance(save, "Editor schließt nach dem Speichern nicht")

		let body = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "E2E-Aufgabe"
		}
		XCTAssertEqual(body["calendarId"] as? String, "cal-privat", "Standardkalender vorausgewählt")
		// Ohne Fälligkeit landet die Aufgabe unter „Heute“.
		waitFor(app.staticTexts["E2E-Aufgabe"], "Neue Aufgabe erscheint nicht in der Zeitleiste")
		attachScreenshot("Aufgabe angelegt")
	}

	/// Termin antippen → Details → Bearbeiten → Titel ändern → Speichern.
	func testTerminBearbeiten() throws {
		launch()
		waitFor(app.staticTexts["Zahnarzt"], "Termin fehlt").tap()
		waitFor(app.navigationBars["Details"], "Detail-Blatt öffnet nicht")
		app.buttons["Bearbeiten"].firstMatch.tap()

		let title = waitFor(app.textFields["edit.summary"], "Bearbeiten-Blatt öffnet nicht")
		title.tap()
		let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20)
		title.typeText(deletes + "Zahnarzt verschoben")
		app.buttons["edit.save"].tap()
		waitForDisappearance(app.textFields["edit.summary"], "Bearbeiten-Blatt schließt nicht")

		let body = try waitForMockRequest("PATCH", pathPrefix: "/api/events/cal-privat/ev-zahnarzt")
		XCTAssertEqual(body["summary"] as? String, "Zahnarzt verschoben")
		XCTAssertEqual(body["allDay"] as? Bool, false, "Uhrzeit-Termin bleibt ein Uhrzeit-Termin")

		// Detail-Blatt zeigt den neuen Titel, danach auch die Zeitleiste.
		waitFor(app.staticTexts["Zahnarzt verschoben"], "Neuer Titel fehlt im Detail-Blatt")
		app.navigationBars["Details"].buttons["Fertig"].tap()
		waitForDisappearance(app.navigationBars["Details"], "Detail-Blatt schließt nicht")
		waitFor(app.staticTexts["Zahnarzt verschoben"], "Neuer Titel fehlt in der Zeitleiste")
	}

	/// „Fehler melden“: Blatt öffnet ohne Absturz (Regression 90fe594) und sendet.
	func testFehlerMeldenBlatt() throws {
		launch()
		waitFor(element("Jetzt"), "Zeitleiste fehlt")
		waitFor(element("feedback.open"), "Fehler-melden-Button fehlt").tap()

		waitFor(app.navigationBars["Fehler melden"], "Fehler-melden-Blatt öffnet nicht")
		XCTAssertEqual(app.state, .runningForeground, "App ist beim Öffnen abgestürzt")
		attachScreenshot("Fehler melden")

		let text = app.textViews["feedback.text"]
		text.tap()
		text.typeText("E2E: Testmeldung aus der CI")
		app.buttons["feedback.send"].tap()

		waitFor(app.staticTexts["Danke für die Meldung!"], "Erfolgsmeldung fehlt")
		let body = try waitForMockRequest("POST", pathPrefix: "/api/feedback")
		XCTAssertEqual(body["description"] as? String, "E2E: Testmeldung aus der CI")
		let context = body["context"] as? [String: Any]
		XCTAssertEqual(context?["app"] as? String, "Horizont (iPhone)")

		app.buttons["Fertig"].firstMatch.tap()
		waitForDisappearance(app.navigationBars["Gemeldet"], "Blatt schließt nicht")
		XCTAssertTrue(element("Jetzt").exists)
	}

	/// Alle Tabs laden ihre Inhalte aus dem Mock.
	func testTabsWechseln() throws {
		launch()
		waitFor(element("Jetzt"), "Zeitleiste fehlt")

		tab("Archiv").tap()
		waitFor(app.staticTexts["Altes Projekttreffen"], "Archiv zeigt den Fixture-Termin nicht")

		tab("Workflows").tap()
		waitFor(app.staticTexts["Umzug vorbereiten"], "Workflow aus den Fixtures fehlt")

		tab("Einstellungen").tap()
		waitFor(app.navigationBars["Einstellungen"], "Einstellungen öffnen nicht")

		tab("Horizont").tap()
		waitFor(app.staticTexts["Zahnarzt"], "Zurück zur Zeitleiste klappt nicht")
	}
}
