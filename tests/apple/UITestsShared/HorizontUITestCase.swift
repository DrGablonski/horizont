import Foundation
import XCTest

/// Gemeinsame Basis der E2E-UI-Tests von iPhone, iPad und macOS.
///
/// Jeder Test setzt den Mock-Server (tests/apple/mock_server.py) auf die
/// Fixtures zurück und startet die App mit `-HZUITestReset` (frischer
/// Zustand, siehe `UITestSupport` in den Apps). Die Mock-URL kommt aus der
/// Umgebung (`HORIZONT_MOCK_URL`, in CI per `TEST_RUNNER_HORIZONT_MOCK_URL`
/// an xcodebuild übergeben), sonst `http://127.0.0.1:8765`.
class HorizontUITestCase: XCTestCase {
	var app: XCUIApplication!

	/// Großzügig: der erste Start im frisch gebooteten Simulator dauert.
	let timeout: TimeInterval = 30

	static var mockURL: String {
		let env = ProcessInfo.processInfo.environment["HORIZONT_MOCK_URL"] ?? ""
		return env.isEmpty ? "http://127.0.0.1:8765" : env
	}

	override func setUpWithError() throws {
		continueAfterFailure = false
		try mockCall("POST", "__reset")
		app = XCUIApplication()
	}

	override func tearDownWithError() throws {
		app?.terminate()
	}

	/// Startet die App. `loggedIn` = mit `-serverURL` direkt in die Hauptansicht
	/// (der Mock bestätigt jede Session), sonst auf dem Login-Bildschirm.
	func launch(loggedIn: Bool = true) {
		var args = ["-HZUITestReset", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
		if loggedIn {
			args += ["-serverURL", Self.mockURL]
		}
		app.launchArguments = args
		app.launch()
		#if os(macOS)
		ensureMainWindow()
		#endif
	}

	#if os(macOS)
	/// Auf den CI-Macs öffnet SwiftUI beim Start per XCUITest kein Fenster der
	/// WindowGroup (die App läuft nur mit Menüleiste + MenuBarExtra). Dann wie
	/// ein Benutzer über „Ablage → Neues Fenster“ eines öffnen.
	private func ensureMainWindow() {
		if app.windows.firstMatch.waitForExistence(timeout: 5) { return }
		app.activate()
		let fileMenu = app.menuBars.menuBarItems
			.matching(NSPredicate(format: "title IN %@", ["File", "Ablage"])).firstMatch
		if fileMenu.waitForExistence(timeout: 5) {
			fileMenu.click()
			let newWindow = fileMenu.menuItems
				.matching(NSPredicate(format: "title == 'Neues Fenster'")).firstMatch
			if newWindow.waitForExistence(timeout: 5) {
				newWindow.click()
			}
		}
		if !app.windows.firstMatch.waitForExistence(timeout: 10) {
			// Letzter Versuch: ⌥⌘N ist das Kürzel für „Neues Fenster“.
			app.typeKey("n", modifierFlags: [.command, .option])
		}
		XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), "Kein Hauptfenster")
	}
	#endif

	// MARK: – Mock-Server

	@discardableResult
	func mockCall(_ method: String, _ path: String) throws -> Data {
		let url = try XCTUnwrap(URL(string: "\(Self.mockURL)/\(path)"))
		var request = URLRequest(url: url)
		request.httpMethod = method
		request.timeoutInterval = 10
		var result: Result<Data, Error> = .failure(URLError(.timedOut))
		let done = expectation(description: "\(method) \(path)")
		URLSession.shared.dataTask(with: request) { data, response, error in
			if let error {
				result = .failure(error)
			} else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
				result = .failure(URLError(.badServerResponse))
			} else {
				result = .success(data ?? Data())
			}
			done.fulfill()
		}.resume()
		wait(for: [done], timeout: 15)
		return try result.get()
	}

	/// Schreibende API-Aufrufe, die der Mock seit dem letzten Reset gesehen hat.
	func mockRequests() throws -> [(method: String, path: String, body: [String: Any])] {
		let data = try mockCall("GET", "__requests")
		let list = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
		return list.map {
			($0["method"] as? String ?? "", $0["path"] as? String ?? "", $0["body"] as? [String: Any] ?? [:])
		}
	}

	// MARK: – Elemente

	/// Erstes Element, dessen Bezeichner, Beschriftung oder (macOS) Wert genau `text` ist.
	func element(_ text: String) -> XCUIElement {
		app.descendants(matching: .any)
			.matching(NSPredicate(format: "identifier == %@ OR label == %@ OR value == %@", text, text, text))
			.firstMatch
	}

	/// Erstes Element, dessen Beschriftung oder Wert `text` enthält.
	func element(containing text: String) -> XCUIElement {
		app.descendants(matching: .any)
			.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text))
			.firstMatch
	}

	@discardableResult
	func waitFor(_ element: XCUIElement, _ message: String,
	             file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
		XCTAssertTrue(element.waitForExistence(timeout: timeout), message, file: file, line: line)
		return element
	}

	func waitForDisappearance(_ element: XCUIElement, _ message: String,
	                          file: StaticString = #filePath, line: UInt = #line) {
		let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
		XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: timeout), .completed, message,
		               file: file, line: line)
	}

	/// Wartet, bis der Mock einen passenden schreibenden Aufruf protokolliert hat.
	func waitForMockRequest(_ method: String, pathPrefix: String,
	                        file: StaticString = #filePath, line: UInt = #line,
	                        where matches: ([String: Any]) -> Bool = { _ in true }) throws -> [String: Any] {
		let deadline = Date().addingTimeInterval(timeout)
		repeat {
			if let hit = try mockRequests().first(where: {
				$0.method == method && $0.path.hasPrefix(pathPrefix) && matches($0.body)
			}) {
				return hit.body
			}
			RunLoop.current.run(until: Date().addingTimeInterval(0.5))
		} while Date() < deadline
		XCTFail("Mock hat kein \(method) \(pathPrefix) erhalten", file: file, line: line)
		return [:]
	}

	/// Screenshot als Anhang im .xcresult (hilft bei roten CI-Läufen).
	func attachScreenshot(_ name: String) {
		#if os(iOS)
		// `app.screenshot()` schneidet im Querformat falsch zu.
		let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
		#else
		let shot = XCTAttachment(screenshot: app.screenshot())
		#endif
		shot.name = name
		shot.lifetime = .keepAlways
		add(shot)
	}

	/// Tippen (iOS) bzw. Klicken (macOS).
	func press(_ element: XCUIElement) {
		#if os(macOS)
		element.click()
		#else
		element.tap()
		#endif
	}

	/// Login-Formular ausfüllen und absenden (alle drei Apps nutzen dieselben IDs).
	func login(server: String = HorizontUITestCase.mockURL, username: String = "demo",
	           password: String = "demo") {
		let serverField = waitFor(app.textFields["login.server"], "Login-Bildschirm fehlt")
		press(serverField)
		let userField = app.textFields["login.username"]
		let passwordField = app.secureTextFields["login.password"]
		#if os(macOS)
		serverField.typeText(server)
		press(userField)
		userField.typeText(username)
		press(passwordField)
		#else
		// „Weiter“ auf der Tastatur: Das nächste Feld kann hinter ihr liegen.
		serverField.typeText(server + "\n")
		userField.typeText(username + "\n")
		#endif
		// Return im Passwortfeld meldet an (onSubmit).
		passwordField.typeText(password + "\n")
	}
}
