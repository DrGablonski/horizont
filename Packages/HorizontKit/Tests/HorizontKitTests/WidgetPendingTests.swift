import Foundation
import XCTest
@testable import HorizontKit

/// Abhaken auf dem Sperrbildschirm darf in der App nicht „zurückspringen":
/// ausstehende Widget-Aktionen überlagern Serverdaten, die optimistische
/// Live-Aktivität rückt weiter, und unveränderte Snapshots lösen kein
/// Neuladen der Widgets aus.
final class WidgetPendingTests: XCTestCase {
	private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
		try JSONDecoder().decode(T.self, from: Data(json.utf8))
	}

	private func tempDirectory() -> URL {
		FileManager.default.temporaryDirectory
			.appendingPathComponent("widget-pending-test-\(UUID().uuidString)")
	}

	private func homeJSON(taskCompleted: Bool) -> String {
		"""
		{"todayKey":"2026-12-07","configured":true,"panels":[
		 {"id":"now","title":"J","subtitle":"s","eventCount":2,"defaultOpen":true,
		  "days":[{"dayKey":"2026-12-07","label":"H","isToday":true,"events":[
		   {"id":"task:cal:t1","uid":"t1","calendarId":"cal","calendarName":"P",
		    "calendarColor":"#2563EB","summary":"Steuer","startMs":0,"endMs":1,
		    "allDay":true,"kind":"task","completed":\(taskCompleted)},
		   {"id":"task:cal:t2","uid":"t2","calendarId":"cal","calendarName":"P",
		    "calendarColor":"#2563EB","summary":"Anderes","startMs":0,"endMs":1,
		    "allDay":true,"kind":"task","completed":false}
		  ]}]}
		]}
		"""
	}

	private func workflowJSON(steps: [(String, Bool)]) -> String {
		let objects = steps.map { "{\"id\":\"\($0.0)\",\"title\":\"T-\($0.0)\",\"done\":\($0.1),\"completedAt\":null}" }
		let active = steps.first { !$0.1 }.map { "\"\($0.0)\"" } ?? "null"
		return """
		{"id":"w1","title":"Wochenplan","notes":"","createdAt":1,"updatedAt":2,\
		"completedAt":null,"activeStepId":\(active),"progress":0.0,\
		"steps":[\(objects.joined(separator: ","))]}
		"""
	}

	// MARK: – Überlagerung Timeline

	func testOffeneAufgabeWirdDurchAusstehendeAktionErledigt() throws {
		let home = try decode(MainEventsResponse.self, homeJSON(taskCompleted: false))
		var pending = PendingWidgetActions()
		pending.add(.task(calendarId: "cal", uid: "t1"))

		let result = pending.applying(to: home)
		let events = result.panels[0].days[0].events
		XCTAssertEqual(events[0].completed, true)
		XCTAssertEqual(events[1].completed, false)   // andere Aufgabe unberührt
	}

	func testVerwaisteAktionWirdIgnoriert() throws {
		let home = try decode(MainEventsResponse.self, homeJSON(taskCompleted: false))
		let now = Date()
		let alt = PendingWidgetAction(kind: .task, parent: "cal", child: "t1",
		                              createdAt: now.addingTimeInterval(-PendingWidgetActions.maxAge - 1))
		let pending = PendingWidgetActions(actions: [alt])
		XCTAssertEqual(pending.applying(to: home, now: now).panels[0].days[0].events[0].completed, false)
	}

	// MARK: – Überlagerung Workflows

	func testSchrittWirdErledigtUndAktiverSchrittRueckt() throws {
		let wf = try decode(Workflow.self, workflowJSON(steps: [("s1", true), ("s2", false), ("s3", false)]))
		var pending = PendingWidgetActions()
		pending.add(.step(workflowId: "w1", stepId: "s2"))

		let result = try XCTUnwrap(pending.applying(to: [wf]).first)
		XCTAssertEqual(result.steps.map(\.done), [true, true, false])
		XCTAssertEqual(result.activeStepId, "s3")
		XCTAssertEqual(result.progress, 2.0 / 3.0, accuracy: 0.0001)
		XCTAssertNil(result.completedAt)
	}

	func testLetzterSchrittSchliesstWorkflowAb() throws {
		let wf = try decode(Workflow.self, workflowJSON(steps: [("s1", true), ("s2", false)]))
		var pending = PendingWidgetActions()
		pending.add(.step(workflowId: "w1", stepId: "s2"))

		let result = try XCTUnwrap(pending.applying(to: [wf]).first)
		XCTAssertNil(result.activeStepId)
		XCTAssertNotNil(result.completedAt)
		XCTAssertEqual(result.progress, 1)
	}

	func testFremderWorkflowBleibtUnveraendert() throws {
		let wf = try decode(Workflow.self, workflowJSON(steps: [("s1", false)]))
		var pending = PendingWidgetActions()
		pending.add(.step(workflowId: "anderer", stepId: "s1"))
		XCTAssertEqual(pending.applying(to: [wf]).first?.steps.first?.done, false)
	}

	// MARK: – Store

	func testStoreAddRemoveUndDateiVerschwindetWennLeer() {
		let directory = tempDirectory()
		defer { try? FileManager.default.removeItem(at: directory) }
		let store = PendingWidgetStore(directory: directory)
		let action = PendingWidgetAction.task(calendarId: "cal", uid: "t1")

		store.add(action)
		store.add(action)   // doppelt eingetragen → nur einmal
		XCTAssertEqual(store.load().actions.count, 1)

		store.remove(action)
		XCTAssertTrue(store.load().isEmpty)
		XCTAssertFalse(FileManager.default.fileExists(
			atPath: directory.appendingPathComponent("widget-pending.json").path))
	}

	// MARK: – Snapshot

	func testSnapshotUpdateMeldetNurEchteAenderungen() {
		let directory = tempDirectory()
		defer { try? FileManager.default.removeItem(at: directory) }
		let store = WidgetStore(directory: directory)

		XCTAssertTrue(store.update { $0.notice = "x" })
		// Nur generatedAt neu → kein Schreiben, kein Neuladen der Widgets.
		XCTAssertFalse(store.update { $0.generatedAt = Date().addingTimeInterval(60) })
		XCTAssertFalse(store.update { $0.notice = "x" })
		XCTAssertTrue(store.update { $0.notice = nil })
	}

	func testMarkStepDoneUndRestore() {
		var snapshot = WidgetSnapshot.empty
		let flow = WidgetSnapshot.Flow(id: "w1", title: "T", doneSteps: 1, totalSteps: 3,
		                               activeStepId: "s2", activeStepTitle: "Kochen")
		snapshot.workflows = [flow]

		snapshot.markStepDone(workflowId: "w1", stepId: "anderer")   // nicht aktuell → nichts
		XCTAssertEqual(snapshot.workflows[0], flow)

		snapshot.markStepDone(workflowId: "w1", stepId: "s2")
		XCTAssertEqual(snapshot.workflows[0].doneSteps, 2)
		XCTAssertNil(snapshot.workflows[0].activeStepId)   // Knopf bis zur Server-Antwort weg

		snapshot.restore(flow: flow)
		XCTAssertEqual(snapshot.workflows[0], flow)
	}

	func testMarkTaskOpenNimmtErledigtZurueck() {
		var snapshot = WidgetSnapshot.empty
		snapshot.items = [WidgetSnapshot.Item(
			id: "task:cal:t1", uid: "t1", calendarId: "cal", summary: "S", dayKey: "2026-12-07",
			startMs: 0, endMs: 1, allDay: true, isTask: true, completed: false, overdue: false)]
		snapshot.markTaskCompleted(calendarId: "cal", uid: "t1")
		XCTAssertTrue(snapshot.items[0].completed)
		snapshot.markTaskOpen(calendarId: "cal", uid: "t1")
		XCTAssertFalse(snapshot.items[0].completed)
	}

	// MARK: – Live-Aktivität optimistisch

	func testLiveAktivitaetRuecktOptimistischWeiter() throws {
		let wf = try decode(Workflow.self, workflowJSON(steps: [("s1", true), ("s2", false), ("s3", false)]))
		let state = WorkflowActivityState(workflow: wf, accent: 0xF0A65A)
		XCTAssertEqual(state.stepId, "s2")

		let next = state.completing(stepId: "s2")
		XCTAssertEqual(next.segments, [true, true, false])
		XCTAssertEqual(next.currentIndex, 2)
		XCTAssertEqual(next.stepTitle, "T-s3")
		XCTAssertNil(next.stepId)          // Knopf aus, bis der Server antwortet
		XCTAssertFalse(next.isFinished)

		// Falscher Schritt (z. B. doppelt getippt) → unverändert.
		XCTAssertEqual(state.completing(stepId: "s3"), state)
	}

	func testLiveAktivitaetLetzterSchrittIstFertig() throws {
		let wf = try decode(Workflow.self, workflowJSON(steps: [("s1", true), ("s2", false)]))
		let next = WorkflowActivityState(workflow: wf, accent: 0).completing(stepId: "s2")
		XCTAssertTrue(next.isFinished)
		XCTAssertEqual(next.stepTitle, "Alle Schritte erledigt")
	}
}
