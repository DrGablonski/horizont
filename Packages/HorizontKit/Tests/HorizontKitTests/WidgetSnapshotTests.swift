import Foundation
import XCTest
@testable import HorizontKit

/// Datenschicht der Widgets: apply(home:/workflows:), Abfragen,
/// markTaskCompleted und WidgetStore-Roundtrip.
final class WidgetSnapshotTests: XCTestCase {
	private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
		try JSONDecoder().decode(T.self, from: Data(json.utf8))
	}

	// MARK: – Hilfs-Builder

	/// EventItem-Antwort des Servers als JSON (wie src/routes/api liefert).
	private func eventJSON(id: String, kind: String, summary: String, startMs: Int, endMs: Int,
	                       allDay: Bool, completed: Bool? = nil, overdue: Bool? = nil) -> String {
		var extras = ""
		if let completed { extras += ",\"completed\":\(completed)" }
		if let overdue { extras += ",\"overdue\":\(overdue)" }
		return """
		{"id":"\(id)","uid":"\(id)","calendarId":"cal","calendarName":"Privat",\
		"calendarColor":"#2563EB","summary":"\(summary)","startMs":\(startMs),"endMs":\(endMs),\
		"allDay":\(allDay),"kind":"\(kind)"\(extras)}
		"""
	}

	private func item(id: String, dayKey: String, startMs: Int, allDay: Bool = false,
	                  isTask: Bool = false, completed: Bool = false, overdue: Bool = false,
	                  summary: String? = nil, uid: String? = nil,
	                  calendarId: String = "cal") -> WidgetSnapshot.Item {
		WidgetSnapshot.Item(id: id, uid: uid ?? id, calendarId: calendarId,
		                    summary: summary ?? id,
		                    dayKey: dayKey, startMs: startMs, endMs: startMs + 1,
		                    allDay: allDay, isTask: isTask, completed: completed,
		                    overdue: overdue, colorHex: "#2563EB")
	}

	// MARK: – apply(home:)

	func testApplyHomeUebernimmtHeuteUndZukunftUndFiltertVergangenheit() throws {
		let home = try decode(MainEventsResponse.self, """
		{"todayKey":"2026-12-07","configured":true,"panels":[
		 {"id":"past","title":"V","subtitle":"s","eventCount":1,"defaultOpen":false,
		  "days":[{"dayKey":"2026-12-06","label":"L","isToday":false,"events":[
		   \(eventJSON(id: "event:cal:0", kind: "event", summary: "Gestern", startMs: 1, endMs: 2, allDay: false))
		  ]}]},
		 {"id":"now","title":"J","subtitle":"s","eventCount":3,"defaultOpen":true,
		  "days":[{"dayKey":"2026-12-07","label":"H","isToday":true,"events":[
		   \(eventJSON(id: "event:cal:1", kind: "event", summary: "Zahnarzt", startMs: 10, endMs: 20, allDay: false)),
		   \(eventJSON(id: "event:cal:2", kind: "event", summary: "Ganztags", startMs: 0, endMs: 1, allDay: true)),
		   \(eventJSON(id: "task:cal:3", kind: "task", summary: "Steuer", startMs: 0, endMs: 1, allDay: true, completed: false, overdue: true))
		  ]}]},
		 {"id":"future","title":"Z","subtitle":"s","eventCount":1,"defaultOpen":false,
		  "days":[{"dayKey":"2026-12-09","label":"L","isToday":false,"events":[
		   \(eventJSON(id: "event:cal:4", kind: "event", summary: "Zukunft", startMs: 5, endMs: 6, allDay: false))
		  ]}]}
		]}
		""")

		var snapshot = WidgetSnapshot.empty
		snapshot.notice = "alter Fehler"
		snapshot.apply(home: home)

		// Vergangenheit (2026-12-06) fliegt raus, Heute + Zukunft bleiben.
		XCTAssertEqual(snapshot.items.count, 4)
		XCTAssertEqual(Set(snapshot.items.map(\.id)),
		               ["event:cal:1", "event:cal:2", "task:cal:3", "event:cal:4"])
		let task = try XCTUnwrap(snapshot.items.first { $0.isTask })
		XCTAssertEqual(task.summary, "Steuer")
		XCTAssertTrue(task.overdue)          // kommt vom Server
		XCTAssertFalse(task.completed)
		XCTAssertEqual(task.colorHex, "#2563EB")
		XCTAssertEqual(task.dayKey, "2026-12-07")
		XCTAssertNil(snapshot.notice)        // Apply räumt den Fehlerhinweis ab
	}

	func testApplyHomeLaedtMehrtaegigeEventsProTagEinMal() throws {
		let multiDay = eventJSON(id: "event:cal:m", kind: "event", summary: "Konferenz",
		                         startMs: 0, endMs: 2, allDay: true)
		let home = try decode(MainEventsResponse.self, """
		{"todayKey":"2026-12-07","configured":true,"panels":[
		 {"id":"now","title":"J","subtitle":"s","eventCount":1,"defaultOpen":true,
		  "days":[{"dayKey":"2026-12-07","label":"H","isToday":true,"events":[\(multiDay)]}]},
		 {"id":"future","title":"Z","subtitle":"s","eventCount":1,"defaultOpen":false,
		  "days":[{"dayKey":"2026-12-08","label":"L","isToday":false,"events":[\(multiDay)]}]}
		]}
		""")
		var snapshot = WidgetSnapshot.empty
		snapshot.apply(home: home)
		XCTAssertEqual(snapshot.items.count, 2)   // pro Tag einmal, gleiche id
	}

	// MARK: – Abfragen

	func testTodayItemsSortierungTermineDannGanztagsDannAufgaben() throws {
		let today = "2026-12-07"
		var snapshot = WidgetSnapshot.empty
		snapshot.items = [
			item(id: "done", dayKey: today, startMs: 50, isTask: true, completed: true),
			item(id: "openToday", dayKey: today, startMs: 60, isTask: true),
			item(id: "allday", dayKey: today, startMs: 0, allDay: true, summary: "Ganztags"),
			item(id: "timedB", dayKey: today, startMs: 200, summary: "Später"),
			item(id: "timedA", dayKey: today, startMs: 100, summary: "Früher"),
			item(id: "openOverdue", dayKey: "2026-12-05", startMs: 10, isTask: true),
			item(id: "otherDay", dayKey: "2026-12-08", startMs: 300, summary: "Morgen")
		]
		let ids = snapshot.todayItems(today).map(\.id)
		XCTAssertEqual(ids, ["timedA", "timedB", "allday", "openOverdue", "openToday", "done"])
	}

	func testOpenTasksDedupliziertUndUeberfaelligZuerst() throws {
		let today = "2026-12-07"
		var snapshot = WidgetSnapshot.empty
		snapshot.items = [
			item(id: "task:c1:u1-b", dayKey: today, startMs: 90, isTask: true, uid: "u1"),  // Duplikat
			item(id: "task:c2:u2", dayKey: "2026-12-09", startMs: 70, isTask: true),
			item(id: "task:c1:u1", dayKey: today, startMs: 80, isTask: true,
			     overdue: true, uid: "u1"),
			item(id: "task:c3:u3", dayKey: today, startMs: 90, isTask: true, completed: true)
		]
		let open = snapshot.openTasks(today)
		XCTAssertEqual(open.map(\.id), ["task:c1:u1", "task:c2:u2"])  // überfällig zuerst, Dedupe, erledigt raus
	}

	func testUpcomingSortiertNachTagGanztagsZuerst() throws {
		let today = "2026-12-07"
		var snapshot = WidgetSnapshot.empty
		snapshot.items = [
			item(id: "d2", dayKey: "2026-12-09", startMs: 5),
			item(id: "d1timed", dayKey: "2026-12-08", startMs: 500),
			item(id: "d1allDay", dayKey: "2026-12-08", startMs: 0, allDay: true),
			item(id: "done", dayKey: "2026-12-08", startMs: 1, completed: true),
			item(id: "today", dayKey: today, startMs: 999)
		]
		XCTAssertEqual(snapshot.upcoming(after: today).map(\.id),
		               ["d1allDay", "d1timed", "d2"])
	}

	func testDayKeyFormat() {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		let date = try! XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7)))
		XCTAssertEqual(WidgetSnapshot.dayKey(for: date, calendar: calendar), "2026-12-07")
	}

	// MARK: – Workflows

	private func workflowJSON(id: String, completedAt: String?, steps: String) -> String {
		"""
		{"id":"\(id)","title":"Wochenplan","notes":"","createdAt":1,"updatedAt":2,\
		"completedAt":\(completedAt ?? "null"),"activeStepId":"s2","progress":0.5,\
		"steps":[\(steps)]}
		"""
	}

	func testApplyWorkflowsNurOffeneMitFortschritt() throws {
		let open = try decode(Workflow.self, workflowJSON(
			id: "w1", completedAt: nil,
			steps: "{\"id\":\"s1\",\"title\":\"A\",\"done\":true,\"completedAt\":3}"
				+ ",{\"id\":\"s2\",\"title\":\"B\",\"done\":false,\"completedAt\":null}"))
		let done = try decode(Workflow.self, workflowJSON(
			id: "w2", completedAt: "123",
			steps: "{\"id\":\"s9\",\"title\":\"C\",\"done\":true,\"completedAt\":1}"))
		var snapshot = WidgetSnapshot.empty
		snapshot.notice = "alter Fehler"
		snapshot.apply(workflows: [open, done])
		XCTAssertEqual(snapshot.workflows.map(\.id), ["w1"])
		let flow = try XCTUnwrap(snapshot.workflows.first)
		XCTAssertEqual(flow.doneSteps, 1)
		XCTAssertEqual(flow.totalSteps, 2)
		XCTAssertEqual(flow.activeStepId, "s2")
		XCTAssertEqual(flow.activeStepTitle, "B")
		XCTAssertNil(snapshot.notice)
	}

	func testApplyEinzelnerWorkflowErsetzenUndEntfernen() throws {
		let open = try decode(Workflow.self, workflowJSON(
			id: "w1", completedAt: nil,
			steps: "{\"id\":\"s1\",\"title\":\"A\",\"done\":false,\"completedAt\":null}"
				+ ",{\"id\":\"s2\",\"title\":\"B\",\"done\":false,\"completedAt\":null}"))
		var snapshot = WidgetSnapshot.empty
		snapshot.apply(workflows: [open])
		XCTAssertEqual(snapshot.workflows.count, 1)

		// Erledigt → entfernt.
		let finished = try decode(Workflow.self, workflowJSON(
			id: "w1", completedAt: "456",
			steps: "{\"id\":\"s1\",\"title\":\"A\",\"done\":true,\"completedAt\":1}"
				+ ",{\"id\":\"s2\",\"title\":\"B\",\"done\":true,\"completedAt\":2}"))
		snapshot.apply(workflow: finished)
		XCTAssertTrue(snapshot.workflows.isEmpty)

		// Neuer offener Workflow → eingefügt.
		let fresh = try decode(Workflow.self, workflowJSON(
			id: "w9", completedAt: nil,
			steps: "{\"id\":\"s1\",\"title\":\"Neu\",\"done\":false,\"completedAt\":null}"))
		snapshot.apply(workflow: fresh)
		XCTAssertEqual(snapshot.workflows.map(\.id), ["w9"])

		// Vorhandener wird ersetzt (kein Duplikat).
		let updated = try decode(Workflow.self, workflowJSON(
			id: "w9", completedAt: nil,
			steps: "{\"id\":\"s1\",\"title\":\"Neu\",\"done\":true,\"completedAt\":3}"))
		snapshot.apply(workflow: updated)
		XCTAssertEqual(snapshot.workflows.count, 1)
		XCTAssertEqual(snapshot.workflows.first?.doneSteps, 1)
	}

	// MARK: – markTaskCompleted

	func testMarkTaskCompletedSetztNurDasRichtige() throws {
		let today = "2026-12-07"
		var snapshot = WidgetSnapshot.empty
		snapshot.items = [
			item(id: "t1", dayKey: today, startMs: 1, isTask: true, uid: "u1"),
			item(id: "t2", dayKey: today, startMs: 2, isTask: true, uid: "u2"),
			item(id: "t3", dayKey: today, startMs: 2, isTask: true, uid: "u1",
			     calendarId: "other"),                                   // anderer Kalender
			item(id: "e1", dayKey: today, startMs: 3, uid: "u1")          // gleiche uid, kein Task
		]
		snapshot.markTaskCompleted(calendarId: "cal", uid: "u1")
		XCTAssertTrue(try XCTUnwrap(snapshot.items.first { $0.id == "t1" }).completed)
		XCTAssertFalse(try XCTUnwrap(snapshot.items.first { $0.id == "t2" }).completed)
		XCTAssertFalse(try XCTUnwrap(snapshot.items.first { $0.id == "t3" }).completed)
		XCTAssertFalse(try XCTUnwrap(snapshot.items.first { $0.id == "e1" }).completed)
	}

	// MARK: – WidgetStore

	func testWidgetStoreRoundtripUndClear() throws {
		let directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("widget-store-test-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: directory) }

		let store = WidgetStore(directory: directory)
		XCTAssertNil(store.load())   // noch nichts gespeichert

		var snapshot = WidgetSnapshot.empty
		// Feste Zeit (ohne Subsekunden), damit der JSON-Roundtrip exakt gleich bleibt.
		snapshot.generatedAt = Date(timeIntervalSince1970: 1_700_000_000)
		snapshot.items = [item(id: "a", dayKey: "2026-12-07", startMs: 1)]
		snapshot.workflows = [WidgetSnapshot.Flow(id: "w", title: "T",
		                                          doneSteps: 0, totalSteps: 2)]
		store.save(snapshot)

		let loaded = try XCTUnwrap(store.load())
		XCTAssertEqual(loaded, snapshot)
		XCTAssertTrue(FileManager.default.fileExists(
			atPath: directory.appendingPathComponent("widget-snapshot.json").path))

		// update lädt, ändert und speichert.
		store.update { $0.notice = "Fehler" }
		XCTAssertEqual(store.load()?.notice, "Fehler")
		XCTAssertEqual(store.load()?.items, snapshot.items)

		store.clear()
		XCTAssertNil(store.load())
	}

	func testWidgetStoreUpdateOhneVorherigesSaveNutzeEmpty() throws {
		let directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("widget-store-test-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: directory) }
		let store = WidgetStore(directory: directory)
		store.update { $0.notice = "x" }
		let loaded = try XCTUnwrap(store.load())
		XCTAssertEqual(loaded.notice, "x")
		XCTAssertTrue(loaded.items.isEmpty)
		XCTAssertEqual(loaded.accent, WidgetSnapshot.Accent(light: 0xB4761F, dark: 0xF0A65A))
	}
}