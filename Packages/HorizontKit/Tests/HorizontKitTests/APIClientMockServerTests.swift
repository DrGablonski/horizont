import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import HorizontKit

/// Spielt den APIClient gegen den hermetischen Mock-Server
/// (tests/apple/mock_server.py) durch. Prüft damit zweierlei: dass der Client
/// die API richtig anspricht und dass die Mock-Fixtures zu den Modellen passen,
/// auf die sich die UI-Tests der Apps verlassen.
///
/// Start: `HORIZONT_MOCK_URL=http://127.0.0.1:8765 swift test`
/// Ohne Variable werden die Tests übersprungen.
final class APIClientMockServerTests: XCTestCase {
	private var baseURL: URL!
	private var client: APIClient!

	override func setUp() async throws {
		guard let raw = ProcessInfo.processInfo.environment["HORIZONT_MOCK_URL"], !raw.isEmpty,
		      let url = URL(string: raw) else {
			throw XCTSkip("HORIZONT_MOCK_URL nicht gesetzt – Mock-Server-Tests übersprungen.")
		}
		baseURL = url
		var req = URLRequest(url: url.appendingPathComponent("__reset"))
		req.httpMethod = "POST"
		_ = try await URLSession.shared.data(for: req)
		client = APIClient(serverURL: url)
	}

	private func allEvents(_ r: MainEventsResponse) -> [EventItem] {
		r.panels.flatMap { $0.days.flatMap(\.events) }
	}

	func testLoginUndFalschesPasswort() async throws {
		let user = try await client.login(username: "demo", password: "demo")
		XCTAssertEqual(user.username, "demo")
		let me = try await client.me()
		XCTAssertEqual(me.id, user.id)

		do {
			_ = try await client.login(username: "demo", password: "falsch")
			XCTFail("Falsches Passwort muss scheitern")
		} catch APIError.unauthorized(let reason) {
			XCTAssertEqual(reason, "Das Passwort ist falsch.")
		}
		do {
			_ = try await client.login(username: "niemand", password: "demo")
			XCTFail("Unbekannter Benutzer muss scheitern")
		} catch APIError.unauthorized(let reason) {
			XCTAssertEqual(reason, "Den Benutzer „niemand“ gibt es nicht.")
		}
	}

	func testAnmeldungOhneServer() async throws {
		let closed = APIClient(serverURL: URL(string: "http://127.0.0.1:9")!)
		do {
			_ = try await closed.login(username: "demo", password: "demo")
			XCTFail("Ohne Server muss die Anmeldung scheitern")
		} catch APIError.network(let reason) {
			XCTAssertTrue(reason.contains("127.0.0.1"), reason)
		}
	}

	func testVerbindungsfehlerNennenDieUrsache() {
		XCTAssertEqual(APIClient.reason(URLError(.cannotFindHost), host: "kalendr.example"),
		               "Den Server „kalendr.example“ gibt es nicht. Prüfe die Adresse.")
		XCTAssertTrue(APIClient.reason(URLError(.timedOut), host: "x").contains("antwortet nicht"))
	}

	func testZeitleisteHatAlleDreiBereiche() async throws {
		let r = try await client.mainEvents()
		XCTAssertTrue(r.configured)
		XCTAssertEqual(r.panels.map(\.id), ["past", "now", "future"])
		let now = try XCTUnwrap(r.panels.first { $0.id == "now" })
		XCTAssertTrue(now.defaultOpen)
		XCTAssertEqual(now.days.first?.isToday, true)
		let titles = allEvents(r).map(\.summary)
		XCTAssertTrue(titles.contains("Zahnarzt"))
		XCTAssertTrue(titles.contains("Kino mit Lea"))
		XCTAssertTrue(titles.contains("Geburtstag Oma"))
	}

	func testAufgabeAnlegenAbhakenLoeschen() async throws {
		let created = try await client.createTask(summary: "API-Aufgabe", calendarId: "cal-privat")
		XCTAssertFalse(created.completed)
		var events = allEvents(try await client.mainEvents())
		let task = try XCTUnwrap(events.first { $0.summary == "API-Aufgabe" })
		XCTAssertEqual(task.kind, "task")

		try await client.updateTaskCompleted(calendarId: task.calendarId, uid: task.uid, completed: true)
		events = allEvents(try await client.mainEvents())
		XCTAssertFalse(events.contains { $0.uid == task.uid }, "Erledigtes fehlt auf der Startseite")

		try await client.updateTaskCompleted(calendarId: task.calendarId, uid: task.uid, completed: false)
		events = allEvents(try await client.mainEvents())
		XCTAssertEqual(events.first { $0.uid == task.uid }?.completed, false)

		try await client.deleteTask(calendarId: task.calendarId, uid: task.uid)
		events = allEvents(try await client.mainEvents())
		XCTAssertFalse(events.contains { $0.uid == task.uid })
	}

	func testAufgabeOhneFaelligkeitAnlegen() async throws {
		let today = try await client.mainEvents().todayKey
		let cases: [(withoutDue: Bool, expected: String?)] = [(false, today), (true, nil)]
		for (withoutDue, expected) in cases {
			let created = try await client.createTask(summary: "Fälligkeit", calendarId: "cal-privat",
			                                          withoutDue: withoutDue)
			let events = allEvents(try await client.mainEvents())
			let task = try XCTUnwrap(events.first { $0.uid == created.uid })
			XCTAssertEqual(task.dueKey, expected)
			try await client.deleteTask(calendarId: task.calendarId, uid: task.uid)
		}
	}

	func testTerminAnlegenUndBearbeiten() async throws {
		let today = try await client.mainEvents().todayKey
		let created = try await client.createEvent(summary: "API-Termin", calendarId: "cal-arbeit",
		                                           dayKey: today, allDay: true)
		XCTAssertTrue(created.allDay)
		let updated = try await client.updateEvent(calendarId: created.calendarId, uid: created.uid,
		                                           summary: "API-Termin (neu)", allDay: true,
		                                           dayKey: today, location: "Büro")
		XCTAssertEqual(updated.summary, "API-Termin (neu)")
		XCTAssertEqual(updated.location, "Büro")
		let events = allEvents(try await client.mainEvents())
		XCTAssertTrue(events.contains { $0.summary == "API-Termin (neu)" })
	}

	func testWorkflowSchrittAbhaken() async throws {
		let workflows = try await client.workflows()
		let wf = try XCTUnwrap(workflows.first)
		XCTAssertEqual(wf.title, "Umzug vorbereiten")
		let step = try XCTUnwrap(wf.steps.first)
		let updated = try await client.updateStep(workflowId: wf.id, stepId: step.id, done: true)
		XCTAssertEqual(updated.progress, 0.5, accuracy: 0.001)
		XCTAssertNotEqual(updated.activeStepId, step.id)
	}

	func testEinstellungsEndpunkte() async throws {
		let cals = try await client.fetchCalendars()
		XCTAssertEqual(cals.calendars.filter(\.isDefault).count, 1)
		let categories = try await client.categories()
		XCTAssertEqual(categories.map(\.name), ["Hoch", "Schule", "Niedrig"])
		let connections = try await client.connections()
		XCTAssertFalse(connections.connections.isEmpty)
		let presets = try await client.providerPresets()
		XCTAssertFalse(presets.isEmpty)
		let notify = try await client.notifyConfig()
		XCTAssertEqual(notify.frequency, .manual)
		let token = try await client.apiToken()
		XCTAssertFalse(token.hasToken)
		let archive = try await client.archiveMonth(nil)
		XCTAssertTrue(archive.days.flatMap(\.events).contains { $0.summary == "Altes Projekttreffen" })
	}

	func testFehlerMelden() async throws {
		let issue = try await FeedbackClient.submit(serverURL: baseURL, text: "Test-Meldung",
		                                            context: ["app": "Tests"], screenshot: Data([1, 2, 3]))
		XCTAssertGreaterThan(issue.index, 0)
		XCTAssertTrue(issue.url.hasPrefix("https://"))
	}
}
