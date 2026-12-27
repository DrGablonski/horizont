import XCTest

/// E2E-Abläufe der iPhone-App gegen den Mock-Server (tests/apple/mock_server.py).
/// Die gemeinsamen Abläufe stehen in `HorizonFlowTests`.
final class HorizontiPhoneUITests: HorizonFlowTests {
	/// „Fehler melden“: Blatt öffnet ohne Absturz (Regression 90fe594) und sendet.
	func testFehlerMeldenBlatt() throws {
		showStart()
		waitFor(byID("feedback.open"), "Fehler-melden-Button fehlt").tap()

		let text = waitFor(app.textViews["feedback.text"], "Fehler-melden-Blatt öffnet nicht")
		XCTAssertEqual(app.state, .runningForeground, "App ist beim Öffnen abgestürzt")
		attachScreenshot("fehler-melden")
		text.tap()
		text.typeText("E2E: Testmeldung aus der CI")
		app.buttons["feedback.send"].tap()

		waitFor(app.staticTexts["Danke für die Meldung!"], "Erfolgsmeldung fehlt")
		let body = try waitForMockRequest("POST", pathPrefix: "/api/feedback")
		XCTAssertEqual(body["description"] as? String, "E2E: Testmeldung aus der CI")
		let context = body["context"] as? [String: Any]
		XCTAssertEqual(context?["app"] as? String, "Horizont (iPhone)")

		app.buttons["Fertig"].firstMatch.tap()
		waitFor(row("Zahnarzt"), "Blatt schließt nicht")
	}
}
