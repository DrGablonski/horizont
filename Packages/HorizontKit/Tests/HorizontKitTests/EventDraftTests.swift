import Foundation
import XCTest
@testable import HorizontKit

final class EventDraftTests: XCTestCase {
	private var calendar: Calendar = {
		var c = Calendar(identifier: .gregorian)
		c.timeZone = TimeZone(identifier: "Europe/Berlin")!
		return c
	}()

	private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 3) -> Date {
		calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
	}

	private func ms(_ d: Date) -> Int { Int(d.timeIntervalSince1970 * 1000) }

	func testNeuerTerminDauertEineStunde() {
		let draft = EventDraft(start: date(10, 14), calendar: calendar)
		XCTAssertEqual(draft.endMs, ms(date(10, 15)))
		XCTAssertNil(draft.endDateKey)
		XCTAssertNil(draft.validationError)
	}

	func testBeginnVerschiebenErhaeltDauer() {
		var draft = EventDraft(startMs: ms(date(10, 14)), endMs: ms(date(10, 16, 30)),
		                       allDay: false, calendar: calendar)
		draft.setStart(date(12, 9))
		XCTAssertEqual(draft.endMs, ms(date(12, 11, 30)))
		XCTAssertEqual(draft.dayKey, "2026-03-12")
	}

	func testEndeMussNachBeginnLiegen() {
		var draft = EventDraft(start: date(10, 14), calendar: calendar)
		draft.end = draft.start
		XCTAssertNotNil(draft.validationError)
		draft.end = date(10, 13)
		XCTAssertNotNil(draft.validationError)
		draft.end = date(11, 1)
		XCTAssertNil(draft.validationError)
	}

	func testMehrtaegigGanztaegigUeberSommerzeit() {
		// 28.–30. März (Umstellung am 29.), Ende exklusiv am 31.
		var draft = EventDraft(startMs: ms(date(28)), endMs: ms(date(31)), allDay: true, calendar: calendar)
		XCTAssertEqual(draft.dayKey, "2026-03-28")
		XCTAssertEqual(draft.endDateKey, "2026-03-30")
		XCTAssertNil(draft.startMs)
		XCTAssertNil(draft.endMs)
		draft.setStart(date(1, 9, month: 4))
		XCTAssertEqual(draft.endDateKey, "2026-04-03")
	}

	func testGanztaegigEndeVorBeginn() {
		var draft = EventDraft(start: date(10, 14), allDay: true, calendar: calendar)
		XCTAssertEqual(draft.endDateKey, "2026-03-10")
		draft.end = date(9, 23)
		XCTAssertNotNil(draft.validationError)
	}

	func testEndeUmMitternachtZaehltZumVortag() {
		var draft = EventDraft(start: date(10, 23), calendar: calendar)
		draft.allDay = true
		XCTAssertEqual(draft.endDateKey, "2026-03-10")
	}
}
