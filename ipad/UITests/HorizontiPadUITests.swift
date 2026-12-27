import XCTest

/// E2E-Abläufe der iPad-App gegen den Mock-Server (tests/apple/mock_server.py).
/// Die gemeinsamen Abläufe stehen in `HorizonFlowTests`, hier im Querformat.
final class HorizontiPadUITests: HorizonFlowTests {
	override func setUpWithError() throws {
		try super.setUpWithError()
		XCUIDevice.shared.orientation = .landscapeLeft
	}

	/// Quer stehen die drei Tage nebeneinander, hochkant untereinander.
	func testSpaltenFolgenDerAusrichtung() throws {
		showStart()
		let tomorrow = text("Morgen")
		// „Heute“ steht auch in der Eingabezeile; die Tagesüberschrift ist die obere.
		let today = app.staticTexts.matching(NSPredicate(format: "label == 'Heute'"))
			.allElementsBoundByIndex.min { $0.frame.minY < $1.frame.minY } ?? text("Heute")
		XCTAssertEqual(today.frame.minY, tomorrow.frame.minY, accuracy: 2, "Quer keine Spalten")
		XCTAssertGreaterThan(tomorrow.frame.minX, today.frame.minX)
		attachScreenshot("quer")

		XCUIDevice.shared.orientation = .portrait
		let stacked = expectation(for: NSPredicate { _, _ in tomorrow.frame.minY > today.frame.minY + 20 },
		                          evaluatedWith: nil)
		XCTAssertEqual(XCTWaiter.wait(for: [stacked], timeout: timeout), .completed, "Hochkant nicht untereinander")
		attachScreenshot("hochkant")
	}
}
