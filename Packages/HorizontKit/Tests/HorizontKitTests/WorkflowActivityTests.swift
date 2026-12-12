import Foundation
import XCTest
@testable import HorizontKit

/// Zustand der Workflow-Live-Aktivität (`WorkflowActivityState`):
/// aktueller/nächster Schritt, Segmente, Position, Endzustand, Codable.
final class WorkflowActivityTests: XCTestCase {
	private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
		try JSONDecoder().decode(T.self, from: Data(json.utf8))
	}

	// MARK: – Hilfs-Builder

	/// Workflow-Antwort des Servers als JSON (wie src/routes/api liefert).
	/// `steps`: Array von {"id","title","done"}-Objekten.
	private func workflowJSON(id: String = "w1", title: String = "Wochenplan",
	                          activeStepId: String? = "s2",
	                          completedAt: String? = nil,
	                          steps: [(id: String, title: String, done: Bool)]) -> String {
		let stepObjects = steps.map { step in
			"{\"id\":\"\(step.id)\",\"title\":\"\(step.title)\","
				+ "\"done\":\(step.done),\"completedAt\":\(step.done ? 5 : 0)}"
		}.joined(separator: ",")
		let active = activeStepId.map { "\"\($0)\"" } ?? "null"
		return """
		{"id":"\(id)","title":"\(title)","notes":"","createdAt":1,"updatedAt":2,\
		"completedAt":\(completedAt ?? "null"),"activeStepId":\(active),\
		"progress":0.0,"steps":[\(stepObjects)]}
		"""
	}

	private func state(_ json: String, accent: UInt64 = 0xF0A65A) throws -> WorkflowActivityState {
		let workflow = try decode(Workflow.self, json)
		return WorkflowActivityState(workflow: workflow, accent: accent)
	}

	private let sampleSteps: [(id: String, title: String, done: Bool)] = [
		("s1", "Einkaufen", true),
		("s2", "Kochen", false),
		("s3", "Aufräumen", false),
		("s4", "Spülen", false)
	]

	// MARK: – aktueller Schritt

	func testStateMitActiveStepIdNutztDiesenAlsAktuellUndNaechstenAlsDanach() throws {
		let state = try state(workflowJSON(steps: sampleSteps))

		XCTAssertEqual(state.title, "Wochenplan")
		XCTAssertEqual(state.stepId, "s2")
		XCTAssertEqual(state.stepTitle, "Kochen")
		XCTAssertEqual(state.nextTitle, "Aufräumen")   // nächster offener nach s2
		XCTAssertEqual(state.segments, [true, false, false, false])
		XCTAssertEqual(state.currentIndex, 1)
		XCTAssertFalse(state.isFinished)
		XCTAssertEqual(state.position, 2)
		XCTAssertEqual(state.accent, 0xF0A65A)
		XCTAssertNil(state.notice)
	}

	func testStateOhneActiveStepIdNimmtErstenOffenen() throws {
		let state = try state(workflowJSON(activeStepId: nil, steps: [
			("s1", "Einkaufen", true),
			("s2", "Kochen", false),
			("s3", "Aufräumen", false)
		]))

		XCTAssertEqual(state.stepId, "s2")             // erster offener
		XCTAssertEqual(state.stepTitle, "Kochen")
		XCTAssertEqual(state.nextTitle, "Aufräumen")
		XCTAssertEqual(state.currentIndex, 1)
		XCTAssertEqual(state.position, 2)
	}

	func testStateActiveStepIdAufErledigtenSchrittFaelltAufErstenOffenenZurueck() throws {
		let state = try state(workflowJSON(activeStepId: "s1", steps: sampleSteps))

		XCTAssertEqual(state.stepId, "s2")             // s1 ist erledigt
		XCTAssertEqual(state.currentIndex, 1)
	}

	func testStateActiveStepIdUnbekanntFaelltAufErstenOffenenZurueck() throws {
		let state = try state(workflowJSON(activeStepId: "s99", steps: sampleSteps))

		XCTAssertEqual(state.stepId, "s2")
		XCTAssertEqual(state.currentIndex, 1)
	}

	func testStateLetzterOffenerAlsAktuellerGreiftAufFrueherenOffenenZurueck() throws {
		// Aktiv ist der letzte offene Schritt (s4): danach gibt es keinen
		// weiteren offenen → nextTitle greift auf den früheren offenen (s3) zurück.
		let state = try state(workflowJSON(activeStepId: "s4", steps: [
			("s1", "Einkaufen", true),
			("s2", "Kochen", true),
			("s3", "Aufräumen", false),
			("s4", "Spülen", false)
		]))

		XCTAssertEqual(state.stepId, "s4")
		XCTAssertEqual(state.nextTitle, "Aufräumen")   // früherer offener (s3)
		XCTAssertEqual(state.currentIndex, 3)
		XCTAssertEqual(state.position, 4)
	}

	func testStateOhneWeiterenOffenenSchrittIstNextTitleNil() throws {
		let state = try state(workflowJSON(activeStepId: "s2", steps: [
			("s1", "Einkaufen", true),
			("s2", "Kochen", false)
		]))

		XCTAssertEqual(state.stepId, "s2")
		XCTAssertNil(state.nextTitle)
	}

	// MARK: – Endzustand

	func testStateFertigWennAlleSchritteErledigt() throws {
		let state = try state(workflowJSON(activeStepId: nil, completedAt: "99", steps: [
			("s1", "Einkaufen", true),
			("s2", "Kochen", true)
		]))

		XCTAssertTrue(state.isFinished)
		XCTAssertNil(state.stepId)
		XCTAssertEqual(state.stepTitle, "Alle Schritte erledigt")
		XCTAssertNil(state.nextTitle)
		XCTAssertEqual(state.segments, [true, true])
		XCTAssertEqual(state.currentIndex, 2)          // == segments.count
		XCTAssertEqual(state.position, 2)              // höchstens segments.count
	}

	func testStateOhneSchritteIstSofortFertig() throws {
		let state = try state(workflowJSON(activeStepId: nil, steps: []))

		XCTAssertTrue(state.isFinished)
		XCTAssertNil(state.stepId)
		XCTAssertEqual(state.stepTitle, "Alle Schritte erledigt")
		XCTAssertEqual(state.currentIndex, 0)
		XCTAssertEqual(state.position, 0)
	}

	func testStateAktivStepIdIrrelevantWennAllesErledigt() throws {
		// activeStepId zeigt auf einen erledigten Schritt, alle sind erledigt.
		let state = try state(workflowJSON(activeStepId: "s1", steps: [
			("s1", "Einkaufen", true)
		]))

		XCTAssertTrue(state.isFinished)
		XCTAssertEqual(state.stepTitle, "Alle Schritte erledigt")
	}

	// MARK: – notice und Codable

	func testStateNoticeIstInitialsNilUndKannGesetztWerden() throws {
		var state = try state(workflowJSON(steps: sampleSteps))
		XCTAssertNil(state.notice)

		state.notice = "Nicht gespeichert – bitte App öffnen"
		XCTAssertEqual(state.notice, "Nicht gespeichert – bitte App öffnen")
		// notice ändert keinen anderen Wert.
		XCTAssertEqual(state.stepId, "s2")
	}

	func testStateCodableRoundtripBleibtGleich() throws {
		let state = try state(workflowJSON(steps: sampleSteps))
		let data = try JSONEncoder().encode(state)
		let decoded = try JSONDecoder().decode(WorkflowActivityState.self, from: data)
		XCTAssertEqual(decoded, state)
	}
}