import Foundation
import XCTest
@testable import HorizontKit

/// Dekodiert Server-Antworten so, wie sie `src/routes/api` liefert
/// (inkl. fehlender optionaler Felder und `null`).
final class ModelDecodingTests: XCTestCase {
	private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
		try JSONDecoder().decode(T.self, from: Data(json.utf8))
	}

	func testMainEventsMitTerminUndAufgabe() throws {
		let r = try decode(MainEventsResponse.self, """
		{"todayKey":"2026-12-03","configured":true,"panels":[
		 {"id":"now","title":"Jetzt","subtitle":"Heute und die kommenden Tage","eventCount":2,"defaultOpen":true,
		  "days":[{"dayKey":"2026-12-03","label":"Heute","isToday":true,"events":[
		   {"id":"event:cal:1","uid":"1","calendarId":"cal","calendarName":"Privat","calendarColor":"#2563eb",
		    "summary":"Zahnarzt","startMs":1,"endMs":2,"allDay":false,"location":null,"kind":"event"},
		   {"id":"task:cal:2","uid":"2","calendarId":"cal","calendarName":"Privat","calendarColor":"#2563eb",
		    "summary":"Steuer","startMs":0,"endMs":1,"allDay":true,"kind":"task","completed":false,
		    "dueKey":"2026-12-03","category":"Hoch","categoryColor":"#dc2626","overdue":false}
		  ]}]}
		]}
		""")
		XCTAssertEqual(r.panels.first?.id, "now")
		let events = try XCTUnwrap(r.panels.first?.days.first?.events)
		XCTAssertEqual(events.map(\.summary), ["Zahnarzt", "Steuer"])
		XCTAssertNil(events[0].location)
		XCTAssertEqual(events[1].kind, "task")
		XCTAssertEqual(events[1].category, "Hoch")
		XCTAssertNil(r.error)
	}

	func testWorkflowOhneAktivenSchritt() throws {
		let wf = try decode(Workflow.self, """
		{"id":"w","title":"Fertig","notes":"","createdAt":1,"updatedAt":2,"completedAt":3,
		 "activeStepId":null,"progress":1,"steps":[{"id":"s","title":"A","done":true,"completedAt":3}]}
		""")
		XCTAssertNil(wf.activeStepId)
		XCTAssertEqual(wf.progress, 1)
		XCTAssertTrue(wf.steps[0].done)
	}

	func testKalenderMitNullFeldern() throws {
		let r = try decode(CalendarsResponse.self, """
		{"configured":true,"errors":[],"primaryId":null,"calendars":[
		 {"id":"c","name":"Privat","color":"#fff","url":"https://x/","connectionId":"k","role":"primary",
		  "writable":true,"writeDisabled":false,"hidden":false,"isDefault":true,"order":null,
		  "colorOverride":null,"supportedComponents":["VEVENT"]}]}
		""")
		XCTAssertEqual(r.calendars.first?.isDefault, true)
		XCTAssertNil(r.calendars.first?.order)
		XCTAssertNil(r.primaryId)
	}

	func testKategorieNormalisierung() {
		XCTAssertEqual(TaskCategories.normalize("  Sehr   wichtig "), "Sehr wichtig")
		XCTAssertNil(TaskCategories.normalize("   "))
		XCTAssertNil(TaskCategories.normalize("a,b"))
		XCTAssertNil(TaskCategories.normalize("a;b"))
		XCTAssertNil(TaskCategories.normalize(String(repeating: "x", count: 41)))
		XCTAssertEqual(TaskCategories.normalize(String(repeating: "x", count: 40))?.count, 40)
	}

	func testFehlertexte() {
		XCTAssertEqual(APIError.unauthorized().errorDescription, "Nicht angemeldet.")
		XCTAssertEqual(APIError.unauthorized("Das Passwort ist falsch.").errorDescription, "Das Passwort ist falsch.")
		XCTAssertEqual(APIError.server("kaputt").errorDescription, "kaputt")
		XCTAssertTrue(APIError.network("weg").errorDescription?.contains("weg") == true)
	}
}
