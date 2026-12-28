#if os(iOS)
import XCTest

/// Abläufe, die iPhone und iPad gleich können: Beide zeigen die Hauptansichten
/// aus HorizontUI. Die Testklassen der Apps erben von hier.
class HorizonFlowTests: HorizontUITestCase {
	/// Die Basis selbst läuft nicht mit, sonst liefe jeder Test doppelt.
	override class var defaultTestSuite: XCTestSuite {
		self == HorizonFlowTests.self ? XCTestSuite(name: "HorizonFlowTests") : super.defaultTestSuite
	}

	// MARK: – Hilfen

	/// Zeile oder Tageszelle: Der Knopf beginnt mit seinem Titel.
	func row(_ title: String) -> XCUIElement {
		app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
	}

	func byID(_ identifier: String) -> XCUIElement {
		app.descendants(matching: .any).matching(identifier: identifier).firstMatch
	}

	func text(_ value: String) -> XCUIElement {
		app.staticTexts[value].firstMatch
	}

	func dayKey(_ offset: Int = 0) -> String {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "yyyy-MM-dd"
		return formatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
	}

	/// Wischt nach oben, bis das Element antippbar ist.
	func scrollTo(_ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
		for _ in 0..<6 where !(element.exists && element.isHittable) {
			app.swipeUp(velocity: .slow)
		}
		XCTAssertTrue(element.waitForExistence(timeout: 5), message, file: file, line: line)
	}

	/// Schreibmarke ans Ende, alles löschen, neu tippen.
	func replace(_ field: XCUIElement, with value: String) {
		field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
		let old = field.value as? String ?? ""
		field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + value)
	}

	func showStart() {
		launch()
		waitFor(row("Zahnarzt"), "Startseite ohne heutigen Termin")
	}

	/// Kurz warten und prüfen, dass nichts geschrieben wurde.
	func assertNoWrite(_ method: String, pathPrefix: String, file: StaticString = #filePath, line: UInt = #line) throws {
		RunLoop.current.run(until: Date().addingTimeInterval(1.5))
		XCTAssertFalse(try mockRequests().contains { $0.method == method && $0.path.hasPrefix(pathPrefix) },
		               "Unerwartetes \(method) \(pathPrefix)", file: file, line: line)
	}

	// MARK: – Anmeldung

	func testAnmeldungMitServerURL() throws {
		launch(loggedIn: false)
		login()
		waitFor(row("Zahnarzt"), "Nach dem Login fehlt die Startseite")
		let body = try waitForMockRequest("POST", pathPrefix: "/api/auth/login")
		XCTAssertEqual(body["username"] as? String, "demo")
	}

	func testAnmeldungMitFalschemPasswort() throws {
		launch(loggedIn: false)
		login(password: "falsch")
		waitFor(element(containing: "Das Passwort ist falsch"), "Fehlermeldung fehlt")
		XCTAssertTrue(app.textFields["login.server"].exists)
	}

	// MARK: – Startseite

	func testStartseiteUndReiter() throws {
		showStart()
		waitFor(text("Jetzt."), "Überschrift „Jetzt.“ fehlt")
		XCTAssertTrue(app.buttons["nav.Horizont"].isSelected)
		XCTAssertTrue(app.tabBars.count == 0, "Es darf keine Tab-Leiste geben")
		XCTAssertTrue(row("Steuererklärung abgeben").exists, "Heutige Aufgabe fehlt")
		attachScreenshot("start")
		scrollTo(row("Team-Meeting"), "Termin von morgen fehlt")
	}

	func testWischenUndPfeileBlaettern() throws {
		showStart()
		app.swipeLeft()
		waitFor(text("Zukunft."), "Wischen nach links zeigt die Zukunft nicht")
		waitFor(row("Geburtstag Oma"), "Termin der Zukunft fehlt")
		attachScreenshot("zukunft")
		app.buttons["period.Jetzt"].tap()
		waitFor(text("Jetzt."), "Pfeil führt nicht zurück")
		app.swipeRight()
		waitFor(text("Vergangenheit."), "Wischen nach rechts zeigt die Vergangenheit nicht")
		waitFor(row("Kino mit Lea"), "Vergangener Termin fehlt")
		app.buttons["nav.Horizont"].tap()
		waitFor(text("Jetzt."), "Der Reiter führt nicht nach „Jetzt“")
	}

	func testTerminAufklappenUndSpeichern() throws {
		showStart()
		row("Zahnarzt").tap()
		let title = waitFor(byID("entry.title"), "Kachel klappt nicht auf")
		XCTAssertEqual(title.value as? String, "Zahnarzt")
		XCTAssertTrue(byID("entry.time").exists)
		XCTAssertEqual(byID("entry.location").value as? String, "Praxis am Markt")
		attachScreenshot("kachel-termin")
		replace(title, with: "Zahnarzt verschoben")
		attachScreenshot("kachel-tastatur")
		byID("entry.done").tap()

		let body = try waitForMockRequest("PATCH", pathPrefix: "/api/events/cal-privat/ev-zahnarzt")
		XCTAssertEqual(body["summary"] as? String, "Zahnarzt verschoben")
		XCTAssertEqual(body["allDay"] as? Bool, false, "Uhrzeit-Termin bleibt ein Uhrzeit-Termin")
		waitForDisappearance(byID("entry.title"), "Kachel schließt nicht")
		waitFor(row("Zahnarzt verschoben"), "Neuer Titel fehlt in der Liste")
	}

	func testAbbrechenVerwirft() throws {
		showStart()
		row("Zahnarzt").tap()
		let title = waitFor(byID("entry.title"), "Kachel klappt nicht auf")
		replace(title, with: "Nicht speichern")
		byID("entry.cancel").tap()
		waitForDisappearance(byID("entry.title"), "Kachel schließt nicht")
		XCTAssertTrue(row("Zahnarzt").exists)
		try assertNoWrite("PATCH", pathPrefix: "/api/events")
	}

	func testTippDanebenSpeichert() throws {
		showStart()
		row("Zahnarzt").tap()
		let title = waitFor(byID("entry.title"), "Kachel klappt nicht auf")
		replace(title, with: "Zahnarzt Kontrolle")
		text("Jetzt.").tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/events/cal-privat/ev-zahnarzt") {
			$0["summary"] as? String == "Zahnarzt Kontrolle"
		}
		waitForDisappearance(byID("entry.title"), "Kachel schließt nicht")
	}

	func testUmblaetternSpeichert() throws {
		showStart()
		row("Zahnarzt").tap()
		let title = waitFor(byID("entry.title"), "Kachel klappt nicht auf")
		replace(title, with: "Zahnarzt mittags\n")
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/events/cal-privat/ev-zahnarzt") {
			$0["summary"] as? String == "Zahnarzt mittags"
		}
		waitForDisappearance(byID("entry.title"), "Return schließt die Kachel nicht")
	}

	func testAufgabeLoeschenMitRueckfrage() throws {
		showStart()
		scrollTo(row("Milch kaufen"), "Aufgabe fehlt")
		row("Milch kaufen").tap()
		scrollTo(byID("entry.delete"), "Papierkorb fehlt")
		byID("entry.delete").tap()
		// Der Papierkorb heißt selbst „Löschen“.
		let confirm = app.buttons.matching(NSPredicate(format: "label == 'Löschen' AND identifier != 'entry.delete'"))
		waitFor(confirm.firstMatch, "Rückfrage fehlt").tap()
		_ = try waitForMockRequest("DELETE", pathPrefix: "/api/tasks/cal-privat/task-milch")
		waitForDisappearance(row("Milch kaufen"), "Aufgabe bleibt stehen")
	}

	func testLangesDrueckenZeigtAktionen() throws {
		showStart()
		row("Zahnarzt").press(forDuration: 1.2)
		waitFor(app.buttons["Bearbeiten"].firstMatch, "Kontextmenü fehlt").tap()
		waitFor(byID("entry.title"), "„Bearbeiten“ klappt die Kachel nicht auf")
	}

	func testAbhakenUndRueckgaengig() throws {
		showStart()
		let toggle = app.buttons["Abhaken: Milch kaufen"]
		scrollTo(toggle, "Haken fehlt")
		toggle.tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/tasks/cal-privat/task-milch") {
			$0["completed"] as? Bool == true
		}
		let undo = waitFor(app.buttons["task.undo"], "„Rückgängig“ fehlt")
		// Kein Bildschirmfoto davor: Es dauert in CI so lange, dass die Meldung verschwindet.
		undo.tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/tasks/cal-privat/task-milch") {
			$0["completed"] as? Bool == false
		}
		waitFor(row("Milch kaufen"), "Aufgabe kommt nicht zurück")
	}

	// MARK: – Eingabezeile

	func testAufgabeAnlegen() throws {
		showStart()
		let composer = app.textFields["home.composer"]
		composer.tap()
		composer.typeText("E2E-Aufgabe")
		// Über der Tastatur darf die Überschrift nicht in die Liste laufen.
		let weekday = DateFormatter()
		weekday.locale = Locale(identifier: "de_DE")
		weekday.dateFormat = "EEEE"
		let date = app.staticTexts
			.matching(NSPredicate(format: "label BEGINSWITH %@", weekday.string(from: Date()) + ",")).firstMatch
		// „Heute“ steht auch in der Eingabezeile; die Tagesüberschrift ist die obere.
		let heading = app.staticTexts.matching(NSPredicate(format: "label == 'Heute'"))
			.allElementsBoundByIndex.min { $0.frame.minY < $1.frame.minY }
		XCTAssertLessThanOrEqual(date.frame.maxY, (heading?.frame.minY ?? 0) + 1, "Überschrift läuft in die Liste")
		attachScreenshot("eingabe")
		app.buttons["composer.create"].tap()
		let body = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "E2E-Aufgabe"
		}
		XCTAssertEqual(body["calendarId"] as? String, "cal-privat", "Standardkalender")
		XCTAssertEqual((body["due"] as? [String: Any])?["key"] as? String, dayKey())
		scrollTo(row("E2E-Aufgabe"), "Neue Aufgabe erscheint nicht")
	}

	func testMehrOeffnetEditor() throws {
		showStart()
		let composer = app.textFields["home.composer"]
		composer.tap()
		composer.typeText("Mit Kategorie")
		app.buttons["composer.more"].tap()
		let summary = waitFor(app.textFields["quickadd.summary"], "Editor öffnet nicht")
		XCTAssertEqual(summary.value as? String, "Mit Kategorie", "Text aus der Eingabezeile fehlt")
		attachScreenshot("neue-aufgabe")
		app.buttons["quickadd.save"].tap()
		waitForDisappearance(app.buttons["quickadd.save"], "Editor schließt nicht")
		_ = try waitForMockRequest("POST", pathPrefix: "/api/tasks") {
			$0["summary"] as? String == "Mit Kategorie"
		}
	}

	/// Wischen auf der Eingabezeile wechselt den Bereich, ohne Umlauf und ohne Textverlust.
	func testEingabezeileWischenWechseltBereich() throws {
		showStart()
		let entry = app.textFields["home.composer"]
		let step = app.textFields["workflow.composer"]
		func expect(_ section: String, file: StaticString = #filePath, line: UInt = #line) {
			let selected = expectation(for: NSPredicate(format: "isSelected == true"),
			                           evaluatedWith: app.buttons["nav.\(section)"])
			XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: timeout), .completed,
			               "Bereich \(section) nicht gewählt", file: file, line: line)
		}

		entry.swipeRight()
		RunLoop.current.run(until: Date().addingTimeInterval(1))
		expect("Horizont")
		// Antippen fokussiert weiterhin; danach schließt ein Tipp daneben die Tastatur.
		entry.tap()
		entry.typeText("Entwurf")
		text("Jetzt.").tap()
		waitForDisappearance(app.keyboards.firstMatch, "Tastatur bleibt offen")

		entry.swipeLeft()
		expect("Kalender")
		waitFor(byID("calendar.day.\(dayKey())"), "Kalender fehlt")
		XCTAssertEqual(entry.value as? String, "Entwurf", "Text geht beim Wechsel verloren")
		entry.swipeLeft()
		expect("Workflows")
		waitFor(step, "Eingabezeile der Workflows fehlt")
		step.swipeLeft()
		RunLoop.current.run(until: Date().addingTimeInterval(1))
		expect("Workflows")
		step.swipeRight()
		expect("Kalender")
		entry.swipeRight()
		expect("Horizont")
		XCTAssertEqual(entry.value as? String, "Entwurf")
		try assertNoWrite("POST", pathPrefix: "/api/tasks")
	}

	// MARK: – Kalender

	func testKalenderMonatUndWoche() throws {
		showStart()
		app.buttons["nav.Kalender"].tap()
		let today = waitFor(byID("calendar.day.\(dayKey())"), "Heute fehlt im Raster")
		XCTAssertTrue(today.isSelected)
		waitFor(row("Zahnarzt"), "Tagesliste fehlt")
		attachScreenshot("kalender-monat")

		app.buttons["calendar.Woche"].tap()
		XCTAssertTrue(app.buttons["calendar.Woche"].isSelected)
		waitFor(byID("calendar.day.\(dayKey())"), "Woche ohne heute")
		attachScreenshot("kalender-woche")
		app.swipeLeft()
		waitFor(app.buttons["calendar.today"], "Nach dem Wischen fehlt „Heute“")
		waitFor(byID("calendar.day.\(dayKey(7))"), "Wischen zeigt nicht die nächste Woche")
		app.buttons["calendar.today"].tap()
		waitFor(row("Zahnarzt"), "„Heute“ führt nicht zurück")

		app.buttons["calendar.Monat"].tap()
		byID("calendar.day.\(dayKey(1))").tap()
		// Am Monatsende liegt morgen auf der nächsten Seite, die dann erscheint.
		waitFor(row("Team-Meeting"), "Der gewählte Tag zeigt seinen Termin nicht")
		row("Team-Meeting").tap()
		waitFor(byID("entry.title"), "Kachel klappt im Kalender nicht auf")
		// Die Liste rückt die Kachel erst nach dem Aufklappen in die Sicht.
		RunLoop.current.run(until: Date().addingTimeInterval(1))
		// Verdeckt gälte der Knopf trotzdem als antippbar, deshalb die Maße.
		let list = app.scrollViews.matching(identifier: "calendar.page").allElementsBoundByIndex
			.first { $0.buttons["entry.delete"].exists }
		XCTAssertLessThanOrEqual(byID("entry.delete").frame.maxY, (list?.frame.maxY ?? 0) + 1,
		                         "Die aufgeklappte Kachel rückt nicht in die Sicht")
		attachScreenshot("kalender-kachel")
	}

	func testFilterBlendetKalenderAus() throws {
		showStart()
		app.buttons["nav.filter"].tap()
		waitFor(row("Privat"), "Filtermenü fehlt").tap()
		// Das Menü bleibt offen; daneben tippen schließt es.
		app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
		waitForDisappearance(row("Zahnarzt"), "Termin trotz Filter sichtbar")
		XCTAssertEqual(app.buttons["nav.filter"].value as? String, "1 von 2")
	}

	// MARK: – Suche, Workflows, Einstellungen

	func testSuche() throws {
		showStart()
		app.buttons["nav.search"].tap()
		let field = waitFor(app.textFields["global.search"], "Suchfeld fehlt")
		field.tap()
		field.typeText("Zahn")
		waitFor(text("Suche."), "Suchseite fehlt")
		waitFor(row("Zahnarzt"), "Treffer fehlt")
		// Auch nach dem Leeren bleibt die Tastatur beim Suchfeld.
		field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
		field.typeText("Team")
		waitFor(row("Team-Meeting"), "Nach dem Leeren kommt keine Suche mehr an")
		attachScreenshot("suche")
		app.buttons["Suche schließen"].tap()
		waitFor(text("Jetzt."), "Suche schließt nicht")
	}

	func testWorkflowSchritte() throws {
		showStart()
		app.buttons["nav.Workflows"].tap()
		waitFor(text("Umzug vorbereiten"), "Workflow fehlt")
		attachScreenshot("workflows")

		app.buttons["step.toggle.step-1"].tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/workflows/wf-umzug/steps/step-1") {
			$0["done"] as? Bool == true
		}

		let composer = app.textFields["workflow.composer"]
		composer.tap()
		composer.typeText("Kaution klären")
		app.buttons["workflow.composer.add"].tap()
		_ = try waitForMockRequest("POST", pathPrefix: "/api/workflows/wf-umzug/steps") {
			$0["title"] as? String == "Kaution klären"
		}
		scrollTo(text("Kaution klären"), "Neuer Schritt fehlt")
	}

	func testWorkflowSchrittUmbenennenUndLoeschen() throws {
		showStart()
		app.buttons["nav.Workflows"].tap()
		waitFor(app.buttons["step.menu.step-2"], "Schritt-Menü fehlt").tap()
		app.buttons["Umbenennen"].tap()
		let field = waitFor(app.textFields["step.rename"], "Eingabefeld fehlt")
		replace(field, with: "Post umleiten\n")
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/workflows/wf-umzug/steps/step-2") {
			$0["title"] as? String == "Post umleiten"
		}
		waitFor(text("Post umleiten"), "Neuer Schritttitel fehlt")

		app.buttons["step.menu.step-2"].tap()
		app.buttons["Löschen …"].tap()
		waitFor(app.buttons["Löschen"].firstMatch, "Rückfrage fehlt").tap()
		_ = try waitForMockRequest("DELETE", pathPrefix: "/api/workflows/wf-umzug/steps/step-2")
		waitForDisappearance(text("Post umleiten"), "Schritt bleibt stehen")
	}

	func testWorkflowAnlegen() throws {
		showStart()
		app.buttons["nav.Workflows"].tap()
		waitFor(text("Umzug vorbereiten"), "Workflow fehlt")
		scrollTo(app.buttons["workflow.new"], "„Neuer Workflow“ fehlt")
		app.buttons["workflow.new"].tap()
		let fields = app.textFields.matching(NSPredicate(format: "label == 'Titel' OR placeholderValue BEGINSWITH 'z. B.'"))
		let title = waitFor(fields.firstMatch, "Dialog fehlt")
		title.tap()
		title.typeText("Steuer 2027")
		app.buttons["workflow.save"].tap()
		_ = try waitForMockRequest("POST", pathPrefix: "/api/workflows") {
			$0["title"] as? String == "Steuer 2027"
		}
		waitForDisappearance(app.buttons["workflow.save"], "Dialog schließt nicht")
		waitFor(element(containing: "Noch keine Schritte"), "Der neue Workflow wird nicht gezeigt")
	}

	func testEinstellungenOeffnenUndSchliessen() throws {
		showStart()
		app.buttons["nav.settings"].tap()
		waitFor(app.buttons["settings.close"], "Einstellungen öffnen nicht")
		// Schmal zeigt zuerst die Liste der Bereiche, breit auch den Inhalt.
		waitFor(element(containing: "Allgemein"), "Bereich „Allgemein“ fehlt")
		attachScreenshot("einstellungen")
		app.buttons["settings.close"].tap()
		waitFor(row("Zahnarzt"), "Zurück zur Startseite klappt nicht")
	}

	// MARK: – Einstellungen ändern

	/// Öffnet einen Bereich der Einstellungen, schmal wie breit.
	func showSettings(_ area: String) {
		showStart()
		app.buttons["nav.settings"].tap()
		waitFor(app.buttons["settings.close"], "Einstellungen öffnen nicht")
		waitFor(row(area), "Bereich „\(area)“ fehlt").tap()
	}

	/// Textfeld an seiner Beschriftung, auch als Passwortfeld.
	func field(_ label: String) -> XCUIElement {
		app.descendants(matching: .any).matching(NSPredicate(
			format: "(elementType == %d OR elementType == %d) AND label == %@",
			XCUIElement.ElementType.textField.rawValue,
			XCUIElement.ElementType.secureTextField.rawValue, label)).firstMatch
	}

	func type(_ value: String, into label: String) {
		let target = waitFor(field(label), "Feld „\(label)“ fehlt")
		scrollTo(target, "Feld „\(label)“ verdeckt")
		// Unter der festen Fußleiste eines Dialogs gälte das Feld trotzdem als antippbar.
		let footer = app.buttons["Abbrechen"].firstMatch
		for _ in 0..<4 where footer.exists && target.frame.maxY > footer.frame.minY {
			app.swipeUp(velocity: .slow)
		}
		target.tap()
		target.typeText(value)
	}

	/// iOS bietet nach einer Passworteingabe an, das Passwort zu sichern.
	func dismissPasswordPrompt() {
		let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
		for _ in 0..<5 {
			for host in [app!, springboard] {
				// Der Systemdialog folgt der Sprache des Simulators, nicht der der App.
				let later = host.buttons.matching(NSPredicate(format: "label IN {'Später', 'Jetzt nicht', 'Not Now'}")).firstMatch
				if later.waitForExistence(timeout: 1) {
					later.tap()
					return
				}
			}
		}
	}

	func categoryNames(_ body: [String: Any]) -> [String] {
		(body["categories"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
	}

	func testKategorienAnlegenUmbenennenLoeschen() throws {
		showSettings("Kategorien")
		let actions = app.buttons["Aktionen für Hoch"]
		waitFor(actions, "Kategorien fehlen")
		type("Haushalt\n", into: "Neue Kategorie")
		let added = try waitForMockRequest("POST", pathPrefix: "/api/categories") {
			self.categoryNames($0).contains("Haushalt")
		}
		XCTAssertEqual(categoryNames(added).count, 4, "Bestehende Kategorien bleiben erhalten")

		scrollTo(app.buttons["Aktionen für Haushalt"], "Neue Kategorie fehlt")
		app.buttons["Aktionen für Haushalt"].tap()
		app.buttons["Umbenennen"].firstMatch.tap()
		let name = waitFor(field("Name"), "Umbenennen-Feld fehlt")
		replace(name, with: "Garten\n")
		_ = try waitForMockRequest("POST", pathPrefix: "/api/categories") {
			self.categoryNames($0).contains("Garten") && !self.categoryNames($0).contains("Haushalt")
		}

		scrollTo(app.buttons["Aktionen für Garten"], "Umbenannte Kategorie fehlt")
		app.buttons["Aktionen für Garten"].tap()
		app.buttons["Löschen"].firstMatch.tap()
		waitFor(app.alerts.buttons["Löschen"], "Rückfrage fehlt").tap()
		_ = try waitForMockRequest("POST", pathPrefix: "/api/categories") {
			self.categoryNames($0).count == 3 && !self.categoryNames($0).contains("Garten")
		}
		waitForDisappearance(app.buttons["Aktionen für Garten"], "Kategorie bleibt stehen")
		attachScreenshot("kategorien")
	}

	func testKalenderAnlegenUmbenennenLoeschen() throws {
		showSettings("Kalenderquellen")
		waitFor(app.buttons["Verbindung Mock-CalDAV verwalten"], "Verbindung fehlt").tap()
		app.buttons["Neuer Kalender …"].tap()
		type("Projekte", into: "Name")
		attachScreenshot("kalender-neu")
		app.buttons["calendar.create"].tap()
		_ = try waitForMockRequest("POST", pathPrefix: "/api/calendars") {
			$0["name"] as? String == "Projekte" && $0["connectionId"] as? String == "conn-mock"
		}

		let menu = app.buttons["Kalender Projekte verwalten"]
		scrollTo(menu, "Neuer Kalender fehlt")
		menu.tap()
		app.buttons["Umbenennen …"].tap()
		replace(waitFor(field("Name"), "Namensfeld fehlt"), with: "Verein")
		app.buttons["calendar.rename"].tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/calendars/") { $0["name"] as? String == "Verein" }

		let renamed = app.buttons["Kalender Verein verwalten"]
		scrollTo(renamed, "Umbenannter Kalender fehlt")
		renamed.tap()
		app.buttons["Löschen …"].tap()
		XCTAssertFalse(app.buttons["calendar.delete"].isEnabled, "Ohne Namen nicht löschbar")
		type("Verein", into: "Name bestätigen")
		app.buttons["calendar.delete"].tap()
		_ = try waitForMockRequest("DELETE", pathPrefix: "/api/calendars/") { $0["name"] as? String == "Verein" }
		waitForDisappearance(renamed, "Kalender bleibt stehen")
		attachScreenshot("kalenderquellen")
	}

	func testKalenderfarbeUndSchalter() throws {
		showSettings("Kalenderquellen")
		let well = waitFor(app.buttons["Farbe von Privat"], "Farbwähler fehlt")
		well.tap()
		// Die Überschrift des Systemwählers; das Raster liegt darunter.
		// Nicht als Navigationsleiste suchen: Unter iOS 26 ist es keine.
		let header = app.staticTexts["Farbe von Privat"].firstMatch
		// Direkt nach dem Seitenwechsel verschluckt das Farbfeld gelegentlich den ersten Tipp.
		if !header.waitForExistence(timeout: 8) { well.tap() }
		waitFor(header, "Farbraster fehlt")
		attachScreenshot("farbwaehler")
		header.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0))
			.withOffset(CGVector(dx: 0, dy: 180)).tap()
		let body = try waitForMockRequest("PATCH", pathPrefix: "/api/calendars/cal-privat") { $0["color"] != nil }
		// iPhone: Blatt mit Schließen-Knopf; iPad: Popover, das ein Tipp daneben schließt.
		let close = app.buttons.matching(NSPredicate(format: "label IN {'Schließen', 'close', 'Close'}")).firstMatch
		// Im iPad-Popover steht der Knopf unsichtbar im Elementbaum, deshalb zählt die Treffbarkeit.
		if close.exists, close.isHittable {
			close.tap()
		} else {
			app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
		}
		waitForDisappearance(header, "Farbwähler bleibt offen")
		XCTAssertNotNil((body["color"] as? String)?.range(of: "^#[0-9A-F]{6}$", options: .regularExpression))
		attachScreenshot("farbe-gewaehlt")

		let visible = app.switches.matching(NSPredicate(format: "label == 'Sichtbar'")).firstMatch
		waitFor(visible, "Schalter fehlt")
		visible.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/calendars/cal-privat") { $0["hidden"] as? Bool == true }
	}

	func testKalenderquelleAnlegenBearbeitenLoeschen() throws {
		showSettings("Kalenderquellen")
		let add = app.buttons["Kalenderquelle hinzufügen"]
		waitFor(app.buttons["Verbindung Mock-CalDAV verwalten"], "Verbindung fehlt")
		scrollTo(add, "Hinzufügen fehlt")
		add.tap()
		type("Zweitserver", into: "Name")
		type("https://dav.invalid/", into: "Adresse")
		type("demo2", into: "Benutzername")
		type("geheim", into: "Passwort")
		attachScreenshot("quelle-neu")
		app.buttons["connection.save"].tap()
		_ = try waitForMockRequest("POST", pathPrefix: "/api/settings") { $0["name"] as? String == "Zweitserver" }
		dismissPasswordPrompt()

		let menu = app.buttons["Verbindung Zweitserver verwalten"]
		scrollTo(menu, "Neue Verbindung fehlt")
		menu.tap()
		app.buttons["Bearbeiten …"].tap()
		replace(waitFor(field("Name"), "Namensfeld fehlt"), with: "Verein-Server")
		app.buttons["connection.save"].tap()
		let edit = try waitForMockRequest("PATCH", pathPrefix: "/api/settings") {
			$0["name"] as? String == "Verein-Server"
		}
		XCTAssertNil(edit["password"], "Leeres Passwort behält das gespeicherte")

		let renamed = app.buttons["Verbindung Verein-Server verwalten"]
		scrollTo(renamed, "Geänderte Verbindung fehlt")
		renamed.tap()
		app.buttons["Löschen …"].tap()
		waitFor(app.alerts.buttons["Löschen"], "Rückfrage fehlt").tap()
		_ = try waitForMockRequest("DELETE", pathPrefix: "/api/settings")
		waitForDisappearance(renamed, "Verbindung bleibt stehen")
	}

	// MARK: – Voller Editor und Workflow bearbeiten

	func testTerminMitOrtSerieUndAnderemKalender() throws {
		showStart()
		let composer = app.textFields["home.composer"]
		composer.tap()
		composer.typeText("Chorprobe")
		app.buttons["composer.time"].tap()
		waitFor(app.buttons["Ohne Uhrzeit"], "Zeitwahl fehlt")
		// Außerhalb schließt Popover bzw. Blatt.
		app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
		waitFor(app.buttons["composer.more"], "„Mehr“ fehlt").tap()
		waitFor(app.buttons["quickadd.save"], "Editor öffnet nicht")
		XCTAssertEqual(app.buttons["quickadd.save"].label, "Termin anlegen")
		type("Gemeindehaus", into: "Ort")
		app.swipeUp(velocity: .slow)
		let recurrence = byID("event.recurrence")
		scrollTo(recurrence, "Wiederholung fehlt")
		recurrence.tap()
		waitFor(app.buttons["Wöchentlich"], "Serienauswahl fehlt").tap()
		app.swipeDown(velocity: .slow)
		let calendar = app.descendants(matching: .any)
			.matching(NSPredicate(format: "label CONTAINS 'Privat · Mock' OR value CONTAINS 'Privat · Mock'")).firstMatch
		if !calendar.waitForExistence(timeout: 5) {
			add(XCTAttachment(string: app.debugDescription))
			XCTFail("Kalenderauswahl fehlt")
		}
		scrollTo(calendar, "Kalenderauswahl verdeckt")
		calendar.tap()
		app.buttons.matching(NSPredicate(format: "label CONTAINS 'Arbeit'")).firstMatch.tap()
		attachScreenshot("neuer-termin")
		app.buttons["quickadd.save"].tap()
		let body = try waitForMockRequest("POST", pathPrefix: "/api/events") {
			$0["summary"] as? String == "Chorprobe"
		}
		XCTAssertEqual(body["location"] as? String, "Gemeindehaus")
		XCTAssertEqual(body["recurrence"] as? String, "weekly")
		XCTAssertEqual(body["calendarId"] as? String, "cal-arbeit")
		XCTAssertEqual(body["allDay"] as? Bool, false)
	}

	func testWorkflowBearbeitenUndLoeschen() throws {
		showStart()
		app.buttons["nav.Workflows"].tap()
		waitFor(app.buttons["workflow.menu"], "Workflow-Menü fehlt").tap()
		app.buttons["Bearbeiten …"].tap()
		replace(waitFor(field("Titel"), "Titelfeld fehlt"), with: "Umzug 2027")
		replace(waitFor(field("Notizen"), "Notizfeld fehlt"), with: "Karton zählen")
		app.buttons["workflow.save"].tap()
		_ = try waitForMockRequest("PATCH", pathPrefix: "/api/workflows/wf-umzug") {
			$0["title"] as? String == "Umzug 2027" && $0["notes"] as? String == "Karton zählen"
		}
		waitFor(text("Umzug 2027"), "Neuer Titel fehlt")

		app.buttons["workflow.menu"].tap()
		app.buttons["Workflow löschen …"].tap()
		attachScreenshot("workflow-loeschen")
		let confirm = app.buttons.matching(NSPredicate(format: "label CONTAINS 'öschen' AND identifier != 'workflow.menu'"))
		waitFor(confirm.firstMatch, "Rückfrage fehlt").tap()
		_ = try waitForMockRequest("DELETE", pathPrefix: "/api/workflows/wf-umzug")
		waitForDisappearance(text("Umzug 2027"), "Workflow bleibt stehen")
	}

	// MARK: – Server nicht erreichbar

	func testSpeichernOhneServerBehaeltDenEntwurf() throws {
		showStart()
		row("Zahnarzt").tap()
		let title = waitFor(byID("entry.title"), "Kachel klappt nicht auf")
		replace(title, with: "Zahnarzt ohne Netz")
		try mockCall("POST", "__fail")
		byID("entry.done").tap()
		scrollTo(byID("entry.error"), "Fehlermeldung in der Kachel fehlt")
		XCTAssertEqual(byID("entry.title").value as? String, "Zahnarzt ohne Netz", "Entwurf geht verloren")
		attachScreenshot("speichern-fehler")

		// Verlassen des Bereichs meldet den Verlust.
		app.buttons["nav.Kalender"].tap()
		waitFor(app.alerts["Nicht gespeichert"], "Hinweis beim Verlassen fehlt")
		attachScreenshot("nicht-gespeichert")
		app.alerts.buttons["OK"].tap()
	}

	func testKategorienOhneServerGesperrt() throws {
		showStart()
		app.buttons["nav.settings"].tap()
		waitFor(app.buttons["settings.close"], "Einstellungen öffnen nicht")
		try mockCall("POST", "__fail")
		waitFor(row("Kategorien"), "Bereich fehlt").tap()
		waitFor(element(containing: "Der Server antwortet gerade nicht"), "Fehlermeldung fehlt")
		XCTAssertFalse(app.buttons["Hinzufügen"].isEnabled, "Ohne Stand des Servers wird nichts gespeichert")
		attachScreenshot("kategorien-ohne-server")
		try assertNoWrite("POST", pathPrefix: "/api/categories")
	}

	func testStartOhneServerZeigtFehler() throws {
		try mockCall("POST", "__fail")
		launch()
		waitFor(element(containing: "Der Server antwortet gerade nicht"), "Fehlermeldung fehlt")
		attachScreenshot("start-ohne-server")
		try mockCall("POST", "__reset")
		app.buttons.matching(NSPredicate(format: "label CONTAINS 'Erneut'")).firstMatch.tap()
		waitFor(row("Zahnarzt"), "Erneuter Versuch lädt nicht")
	}

	// MARK: – Mitteilungen

	private var springboard: XCUIApplication {
		XCUIApplication(bundleIdentifier: "com.apple.springboard")
	}

	/// Tippt auf den Schalter selbst; die Mitte trifft nur die Beschriftung.
	private func flip(_ identifier: String) {
		let toggle = waitFor(app.switches[identifier], "Schalter „\(identifier)“ fehlt")
		scrollTo(toggle, "Schalter „\(identifier)“ verdeckt")
		toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
			.withOffset(CGVector(dx: -28, dy: 0)).tap()
	}

	private func isOn(_ identifier: String) -> Bool {
		app.switches[identifier].value as? String == "1"
	}

	/// Schaltet Mitteilungen ein und bestätigt die Frage des Systems.
	private func enableNotifications() {
		flip("notify.master")
		let allow = springboard.buttons.matching(NSPredicate(format: "label IN {'Erlauben', 'Allow'}")).firstMatch
		// Das System fragt nur beim ersten Mal je Installation.
		if allow.waitForExistence(timeout: 4) { allow.tap() }
		waitFor(app.switches["notify.events"], "Mitteilungen bleiben aus")
	}

	/// Schmal liegt der Schließen-Knopf nur auf der Übersicht.
	private func closeSettings() {
		let close = app.buttons["settings.close"]
		if !(close.exists && close.isHittable) {
			app.navigationBars["Mitteilungen"].buttons.element(boundBy: 0).tap()
		}
		waitFor(close, "Schließen-Knopf fehlt").tap()
	}

	private func openNotificationSettings() {
		app.buttons["nav.settings"].tap()
		waitFor(row("Mitteilungen"), "Bereich „Mitteilungen“ fehlt").tap()
		waitFor(app.switches["notify.master"], "Seite „Mitteilungen“ fehlt")
	}

	private func banner(containing value: String) -> XCUIElement {
		springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
	}

	private func sendPreview(_ name: String) {
		let menu = waitFor(byID("notify.test"), "„Testen“ fehlt")
		scrollTo(menu, "„Testen“ verdeckt")
		menu.tap()
		waitFor(app.buttons[name], "Vorlage „\(name)“ fehlt").tap()
	}

	func testMitteilungenEinrichten() throws {
		showSettings("Mitteilungen")
		XCTAssertFalse(app.switches["notify.events"].exists, "Ohne Schalter keine Einzelheiten")
		enableNotifications()
		flip("notify.dayPlan")
		waitFor(app.datePickers.firstMatch, "Uhrzeit für den Tagesplan fehlt")
		flip("notify.overdue")
		let overview = waitFor(byID("notify.overview"), "Übersicht fehlt")
		let planned = expectation(for: NSPredicate(format: "label BEGINSWITH 'Geplant:'"), evaluatedWith: overview)
		XCTAssertEqual(XCTWaiter.wait(for: [planned], timeout: timeout), .completed, "Nichts geplant: \(overview.label)")
		attachScreenshot("mitteilungen")

		let privat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Privat'")).firstMatch
		scrollTo(privat, "Kalenderfilter fehlt")
		privat.tap()
		XCTAssertTrue(privat.isSelected, "Filter nicht gewählt")
		scrollTo(app.buttons["Hoch"], "Kategoriefilter fehlt")
		scrollTo(byID("notify.reset"), "„Zurücksetzen“ fehlt")
		attachScreenshot("mitteilungen-filter")

		// Die Auswahl bleibt nach dem Schließen.
		closeSettings()
		waitFor(row("Zahnarzt"), "Zurück zur Startseite klappt nicht")
		openNotificationSettings()
		XCTAssertTrue(isOn("notify.master") && isOn("notify.dayPlan") && isOn("notify.overdue"))
	}

	/// Tagesplan führt nach „Jetzt“, eine Terminerinnerung zum Eintrag.
	func testAngetippteMitteilungOeffnetDieStelle() throws {
		showStart()
		app.swipeLeft()
		waitFor(text("Zukunft."), "Wischen zeigt die Zukunft nicht")
		openNotificationSettings()
		enableNotifications()

		sendPreview("Tagesplan")
		let plan = waitFor(banner(containing: "Heute · "), "Tagesplan kommt nicht an")
		attachScreenshot("banner-tagesplan")
		plan.tap()
		closeSettings()
		waitFor(text("Jetzt."), "Der Tagesplan führt nicht nach „Jetzt“")

		openNotificationSettings()
		sendPreview("Nächster Termin")
		waitFor(banner(containing: "Nächster Termin:"), "Terminmitteilung kommt nicht an").tap()
		closeSettings()
		waitFor(byID("entry.title"), "Der Termin wird nicht aufgeklappt")
	}

	/// Im Voraus geplant: Der Tagesplan kommt auch bei beendeter App.
	func testGeplanterTagesplanKommtBeiBeendeterApp() throws {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "HH:mm"
		let time = formatter.string(from: Date().addingTimeInterval(120))
		app.launchArguments = ["-HZUITestReset", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
		                       "-serverURL", Self.mockURL,
		                       "-hz.notify.dayPlanOn", "YES", "-hz.notify.dayPlanTime", time]
		app.launch()
		waitFor(row("Zahnarzt"), "Startseite ohne heutigen Termin")
		openNotificationSettings()
		enableNotifications()
		let overview = waitFor(byID("notify.overview"), "Übersicht fehlt")
		scrollTo(overview, "Übersicht verdeckt")
		let planned = expectation(for: NSPredicate(format: "label BEGINSWITH 'Geplant:'"), evaluatedWith: overview)
		XCTAssertEqual(XCTWaiter.wait(for: [planned], timeout: timeout), .completed, "Nichts geplant")
		app.terminate()
		XCTAssertTrue(banner(containing: "Heute · ").waitForExistence(timeout: 150),
		              "Geplanter Tagesplan kommt nicht an")
		attachScreenshot("banner-geplant")
	}

	/// Wie eine angetippte Terminerinnerung.
	func testMitteilungOeffnetEintrag() throws {
		app.launchArguments = ["-HZUITestReset", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
		                       "-serverURL", Self.mockURL,
		                       "-HZUITestOpenEntry", "event:cal-arbeit:ev-meeting"]
		// Mehrmals: Beim Kaltstart ging das Aufklappen nur manchmal verloren.
		for _ in 0..<3 {
			app.launch()
			let title = waitFor(byID("entry.title"), "Der Eintrag wird nicht aufgeklappt")
			XCTAssertEqual(title.value as? String, "Team-Meeting")
			app.terminate()
		}
	}
}
#endif
