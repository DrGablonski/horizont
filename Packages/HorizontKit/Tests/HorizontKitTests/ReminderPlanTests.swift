import Foundation
import XCTest
@testable import HorizontKit

final class ReminderPlanTests: XCTestCase {
	/// Bezugszeit der Testdaten: 1_800_000_000 s.
	private let now = Date(timeIntervalSince1970: 1_800_000_000)
	private let utc = TimeZone(identifier: "UTC")!

	private func event(_ uid: String, startOffset: Int, allDay: Bool = false,
	                   kind: String = "event") -> String {
		let start = (1_800_000_000 + startOffset) * 1000
		return """
		{"id":"\(uid)","uid":"\(uid)","calendarId":"c","calendarName":"K","calendarColor":"#000",
		 "summary":"\(uid)","startMs":\(start),"endMs":\(start + 1000),"allDay":\(allDay),"kind":"\(kind)"}
		"""
	}

	private func home(_ events: [String], error: String? = nil) throws -> MainEventsResponse {
		let list = events.joined(separator: ",")
		let errorField = error.map { ",\"error\":\"\($0)\"" } ?? ""
		let json = """
		{"todayKey":"2027-01-15","configured":true\(errorField),"panels":[{"id":"now","title":"","subtitle":"",
		 "eventCount":0,"defaultOpen":true,"days":[{"dayKey":"2027-01-15","label":"","isToday":true,"events":[\(list)]}]}]}
		"""
		return try JSONDecoder().decode(MainEventsResponse.self, from: Data(json.utf8))
	}

	func testPlantNurKuenftigeTermineMitUhrzeitSortiertUndOhneDoppelte() throws {
		let data = try home([
			event("spaet", startOffset: 7200),
			event("frueh", startOffset: 3600),
			event("frueh", startOffset: 3600),
			event("zuknapp", startOffset: 300),
			event("ganztags", startOffset: 3600, allDay: true),
			event("aufgabe", startOffset: 3600, kind: "task"),
		])
		let plan = ReminderPlan.plan(home: data, leadMinutes: 15, now: now, timeZone: utc)
		XCTAssertEqual(plan.map(\.title), ["frueh", "spaet"])
		XCTAssertEqual(plan.first?.fireDate, now.addingTimeInterval(3600 - 900))
		XCTAssertTrue(plan.allSatisfy { $0.id.hasPrefix(ReminderPlan.idPrefix) })
	}

	func testBegrenztAufDasSystemlimit() throws {
		let data = try home((1...80).map { event("e\($0)", startOffset: $0 * 3600) })
		let plan = ReminderPlan.plan(home: data, leadMinutes: 0, now: now, timeZone: utc)
		XCTAssertEqual(plan.count, ReminderPlan.limit)
		XCTAssertEqual(plan.first?.title, "e1")
	}

	func testUnvollstaendigeAntwort() throws {
		XCTAssertTrue(ReminderPlan.isComplete(try home([])))
		XCTAssertFalse(ReminderPlan.isComplete(try home([], error: "Verbindung fehlgeschlagen")))
	}
}
