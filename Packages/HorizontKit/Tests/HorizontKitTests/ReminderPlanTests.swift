import Foundation
import XCTest
@testable import HorizontKit

final class ReminderPlanTests: XCTestCase {
	private var calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
		return calendar
	}()

	// MARK: – Testdaten

	/// Tag relativ zum Bezugstag 15.01.2027, mit Uhrzeit.
	private func at(_ offset: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
		let base = calendar.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: hour, minute: minute))!
		return calendar.date(byAdding: .day, value: offset, to: base)!
	}

	private func key(_ offset: Int) -> String {
		let parts = calendar.dateComponents([.year, .month, .day], from: at(offset))
		return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
	}

	private func event(_ uid: String, day: Int = 0, _ hour: Int, _ minute: Int = 0, minutes: Int = 60,
	                   allDay: Bool = false, cal: String = "privat", location: String? = nil) -> (Int, [String: Any]) {
		let start = Int(at(day, hour, minute).timeIntervalSince1970) * 1000
		var item: [String: Any] = [
			"id": "\(cal)|\(uid)|\(start)", "uid": uid, "calendarId": cal, "calendarName": cal.capitalized,
			"calendarColor": "#000000", "summary": uid, "startMs": start, "endMs": start + minutes * 60_000,
			"allDay": allDay, "kind": "event",
		]
		item["location"] = location
		return (day, item)
	}

	/// Aufgabe in der Tagesgruppe `shown`, fällig am Tag `due`.
	private func task(_ uid: String, due: Int?, shown: Int = 0, cal: String = "privat",
	                  category: String? = nil, completed: Bool = false) -> (Int, [String: Any]) {
		var item: [String: Any] = [
			"id": "\(cal)|\(uid)", "uid": uid, "calendarId": cal, "calendarName": cal.capitalized,
			"calendarColor": "#000000", "summary": uid, "startMs": 0, "endMs": 1, "allDay": true,
			"kind": "task", "completed": completed,
		]
		item["dueKey"] = due.map(key)
		item["category"] = category
		return (shown, item)
	}

	private func home(_ items: [(Int, [String: Any])], error: String? = nil) throws -> MainEventsResponse {
		let days = Dictionary(grouping: items, by: \.0).sorted { $0.key < $1.key }.map { offset, entries in
			["dayKey": key(offset), "label": "", "isToday": offset == 0, "events": entries.map(\.1)] as [String: Any]
		}
		var json: [String: Any] = [
			"todayKey": key(0), "configured": true,
			"panels": [["id": "now", "title": "", "subtitle": "", "eventCount": 0, "defaultOpen": true, "days": days]],
		]
		json["error"] = error
		return try JSONDecoder().decode(MainEventsResponse.self, from: JSONSerialization.data(withJSONObject: json))
	}

	private func settings(_ change: (inout ReminderSettings) -> Void = { _ in }) -> ReminderSettings {
		var settings = ReminderSettings()
		settings.master = true
		change(&settings)
		return settings
	}

	private func plan(_ home: MainEventsResponse, _ settings: ReminderSettings, now: Date,
	                  delivered: Set<String> = []) -> [PlannedReminder] {
		ReminderPlan.plan(home: home, settings: settings, now: now, delivered: delivered, calendar: calendar)
	}

	private func digests(_ plan: [PlannedReminder], _ kind: ReminderContent.Kind) -> [PlannedReminder] {
		plan.filter { $0.content.kind == kind }
	}

	// MARK: – Termine

	func testAusgeschaltetPlantNichts() throws {
		var off = ReminderSettings()
		off.dayPlanOn = true
		XCTAssertTrue(plan(try home([event("a", 12)]), off, now: at(0, 6)).isEmpty)
	}

	func testTermineMitUhrzeitSortiertOhneDoppelte() throws {
		let data = try home([
			event("spaet", 12), event("frueh", 11, location: "Praxis"), event("frueh", 11),
			event("vorbei", 7), event("ganztags", 0, allDay: true), task("aufgabe", due: 0),
		])
		let result = plan(data, settings { $0.eventLead = 15 }, now: at(0, 9))
		XCTAssertEqual(result.map(\.title), ["Gleich: frueh", "Gleich: spaet"])
		XCTAssertEqual(result.first?.fireDate, at(0, 10, 45))
		XCTAssertEqual(result.first?.body, "11:00 · Privat · noch 15 Min · Praxis")
		XCTAssertEqual(result.first?.content.target, .entry(data.panels[0].days[0].events[1].id))
		XCTAssertTrue(result.allSatisfy { $0.id.hasPrefix(ReminderPlan.idPrefix) })
	}

	func testEinTagVorlaufNenntDasDatum() throws {
		let result = plan(try home([event("a", day: 3, 11)]), settings { $0.eventLead = 1440 }, now: at(0, 9))
		XCTAssertEqual(result.first?.body, "18.01., 11:00 · Privat · noch 24 h")
	}

	func testKalenderFilter() throws {
		let data = try home([event("a", 12), event("b", 13, cal: "arbeit")])
		let result = plan(data, settings { $0.calendars = ["arbeit"] }, now: at(0, 9))
		XCTAssertEqual(result.map(\.title), ["Gleich: b"])
	}

	func testVerpasstesWirdBisZu30MinutenNachgeholt() throws {
		let data = try home([event("a", 12)])
		let late = plan(data, settings(), now: at(0, 12, 5))
		XCTAssertEqual(late.first?.title, "Läuft jetzt: a")
		XCTAssertEqual(late.first?.fireDate, at(0, 12, 5).addingTimeInterval(ReminderPlan.catchUpDelay))
		XCTAssertTrue(plan(data, settings(), now: at(0, 12, 25)).isEmpty)
		// Schon beendet.
		XCTAssertTrue(plan(try home([event("b", 12, minutes: 5)]), settings(), now: at(0, 12, 10)).isEmpty)
	}

	func testZugestelltesKommtNichtNochEinmal() throws {
		let data = try home([event("a", 12)])
		let first = plan(data, settings(), now: at(0, 9))
		let log = ReminderLog.update([:], scheduled: first, now: at(0, 9))
		// Vor der Sollzeit wird dieselbe Kennung nur ersetzt.
		XCTAssertEqual(plan(data, settings(), now: at(0, 11),
		                    delivered: ReminderLog.delivered(log, now: at(0, 11))).map(\.id), first.map(\.id))
		let delivered = ReminderLog.delivered(log, now: at(0, 11, 51))
		XCTAssertEqual(delivered, Set(first.map(\.id)))
		XCTAssertTrue(plan(data, settings(), now: at(0, 11, 51), delivered: delivered).isEmpty)
		// Ein neuer Vorlauf darf noch einmal melden.
		XCTAssertEqual(plan(data, settings { $0.eventLead = 5 }, now: at(0, 11, 51), delivered: delivered).count, 1)
	}

	// MARK: – Tagesplan und Überfälliges

	func testTagesplanWieAmMac() throws {
		let data = try home([
			event("frueh", 9), event("ganz", 0, allDay: true), event("morgen", day: 1, 9),
			task("heute", due: 0), task("alt", due: -3), task("ohne", due: nil),
			task("uebermorgen", due: 2, shown: 2), task("fertig", due: 0, completed: true),
		])
		let result = digests(plan(data, settings { $0.dayPlanOn = true; $0.eventsOn = false }, now: at(0, 6)), .dayPlan)
		XCTAssertEqual(result.count, ReminderPlan.digestDays)
		XCTAssertEqual(result[0].fireDate, at(0, 7, 30))
		XCTAssertEqual(result[0].title, "Heute · 2 Termine · 3 Aufgaben")
		XCTAssertEqual(result[0].body, "09:00 · frueh\nganztags · ganz\n3 offene Aufgaben")
		XCTAssertEqual(result[0].content.target, .today)
		// Am Folgetag ist das Heutige überfällig und zählt mit.
		XCTAssertEqual(result[1].title, "Heute · 1 Termin · 3 Aufgaben")
		XCTAssertEqual(result[2].title, "Heute · 0 Termine · 4 Aufgaben")
		XCTAssertEqual(result[2].body, "4 offene Aufgaben")
	}

	func testLeererTagesplanUndWeitereTermine() throws {
		let data = try home((1...6).map { event("e\($0)", day: 1, 8 + $0) })
		let result = plan(data, settings { $0.dayPlanOn = true; $0.eventsOn = false }, now: at(0, 6))
		XCTAssertEqual(result[0].body, "Nichts geplant.")
		XCTAssertEqual(result[1].body.components(separatedBy: "\n").last, "+ 2 weitere Termine")
	}

	func testUeberfaelligesErstWennEtwasUeberfaelligIst() throws {
		let data = try home([task("steuer", due: 1, shown: 1)])
		let result = digests(plan(data, settings { $0.overdueOn = true }, now: at(0, 6)), .overdue)
		// Heute und morgen nichts, ab übermorgen.
		XCTAssertEqual(result.count, ReminderPlan.digestDays - 2)
		XCTAssertEqual(result[0].fireDate, at(2, 8))
		XCTAssertEqual(result[0].title, "Eine Aufgabe überfällig")
		XCTAssertEqual(result[0].body, "• steuer · fällig 16.01.")
		XCTAssertEqual(result[0].content.target, .entry("privat|steuer"))
	}

	func testUeberfaelligSortiertMitKategorieFilter() throws {
		let data = try home([
			task("b", due: -1, category: "Hoch"), task("a", due: -5, category: "Hoch"),
			task("c", due: -2), task("d", due: -2, category: "Niedrig"),
		])
		let result = plan(data, settings { $0.overdueOn = true; $0.categories = ["Hoch"] }, now: at(0, 6))
		XCTAssertEqual(result[0].title, "2 Aufgaben überfällig")
		XCTAssertEqual(result[0].body, "• a · fällig 10.01.\n• b · fällig 14.01.")
		XCTAssertEqual(result[0].content.target, .today)
	}

	func testSammelmeldungWirdDreiStundenNachgeholtUndNurEinmalAmTag() throws {
		let data = try home([task("alt", due: -1)])
		let choice = settings { $0.overdueOn = true }
		let late = plan(data, choice, now: at(0, 10, 59))
		XCTAssertEqual(late[0].fireDate, at(0, 10, 59).addingTimeInterval(ReminderPlan.catchUpDelay))
		XCTAssertEqual(plan(data, choice, now: at(0, 11, 1))[0].fireDate, at(1, 8))
		// Heute schon gekommen: auch eine neue Uhrzeit meldet erst morgen wieder.
		var moved = choice
		moved.overdueTime = "12:00"
		XCTAssertEqual(plan(data, moved, now: at(0, 11), delivered: [late[0].id])[0].fireDate, at(1, 12))
	}

	func testTageNurSoweitDieDatenReichen() throws {
		let data = try home([])
		let choice = settings { $0.dayPlanOn = true }
		XCTAssertEqual(plan(data, choice, now: at(30, 6)).count, 3)
		XCTAssertTrue(plan(data, choice, now: at(40, 6)).isEmpty)
	}

	func testGemeinsamesKontingentInZeitlicherReihenfolge() throws {
		let data = try home((0..<80).map { event("e\($0)", day: $0 / 20, 10 + $0 % 12) }
			+ [task("alt", due: -1)])
		let result = plan(data, settings { $0.dayPlanOn = true; $0.overdueOn = true }, now: at(0, 6))
		XCTAssertEqual(result.count, ReminderPlan.limit)
		XCTAssertEqual(result.map(\.fireDate), result.map(\.fireDate).sorted())
		// Tagesplan und Überfälliges der nahen Tage sind dabei, ferne verdrängen keine Termine.
		XCTAssertEqual(digests(result, .dayPlan).count, 3)
		XCTAssertEqual(digests(result, .overdue).count, 3)
		XCTAssertEqual(digests(result, .event).count, ReminderPlan.limit - 6)
	}

	// MARK: – Erledigt, gelöscht, aufgeräumt

	func testErledigtesVerschwindetAusGeplantem() throws {
		let data = try home([event("termin", 12), task("eins", due: -1), task("zwei", due: -1)])
		let result = plan(data, settings { $0.dayPlanOn = true; $0.overdueOn = true }, now: at(0, 6))
		let one = EventItem.reminderKey(calendarId: "privat", uid: "eins")
		let two = EventItem.reminderKey(calendarId: "privat", uid: "zwei")
		let overdue = digests(result, .overdue)[0].content
		XCTAssertEqual(overdue.removing(key: one)?.title, "Eine Aufgabe überfällig")
		XCTAssertNil(overdue.removing(key: one)?.removing(key: two))
		XCTAssertEqual(digests(result, .dayPlan)[0].content.removing(key: one)?.title, "Heute · 1 Termin · 1 Aufgabe")
		XCTAssertNil(digests(result, .event)[0].content.removing(
			key: EventItem.reminderKey(calendarId: "privat", uid: "termin")))
		// Der Inhalt übersteht den Weg durch die Mitteilung.
		XCTAssertEqual(try JSONDecoder().decode(ReminderContent.self, from: JSONEncoder().encode(overdue)), overdue)

		let without = data.removingReminderEntry(key: one).removingReminderEntry(key: two)
		XCTAssertTrue(digests(plan(without, settings { $0.overdueOn = true }, now: at(0, 6)), .overdue).isEmpty)
	}

	func testVeralteteAusstehendeFallenWeg() {
		let now = at(0, 9)
		let t = now.timeIntervalSince1970
		let log = ["hz.n.weg": t + 60, "hz.n.gerade": t - 1, "hz.n.bleibt": t + 60]
		let stale = ReminderLog.stale(
			pending: ["hz.n.weg", "hz.n.gerade", "hz.n.bleibt", "hz.n.unbekannt", "hz.termin.alt", "hz.test.x", "fremd"],
			planned: ["hz.n.bleibt"], log: log, now: now)
		XCTAssertEqual(stale, ["hz.n.weg", "hz.n.unbekannt", "hz.termin.alt"])
	}

	func testMerkzettelBehaeltZugestelltesZweiWochen() {
		let now = at(0, 9)
		let t = now.timeIntervalSince1970
		let log = ["alt": t - 15 * 86_400, "neulich": t - 3600, "kuenftig": t + 3600]
		XCTAssertEqual(ReminderLog.update(log, scheduled: [], now: now), ["neulich": t - 3600])
	}

	func testUnvollstaendigeAntwort() throws {
		XCTAssertTrue(ReminderPlan.isComplete(try home([])))
		XCTAssertFalse(ReminderPlan.isComplete(try home([], error: "Verbindung fehlgeschlagen")))
	}

	// MARK: – Vorschau

	func testVorschau() throws {
		let data = try home([event("a", 12), event("x", 10, cal: "arbeit")])
		let choice = settings { $0.calendars = ["privat"] }
		func preview(_ kind: ReminderPlan.Preview, _ home: MainEventsResponse?) -> ReminderContent {
			ReminderPlan.preview(kind, home: home, settings: choice, now: at(0, 9), calendar: calendar)
		}
		XCTAssertEqual(preview(.test, nil).title, "Horizont")
		XCTAssertEqual(preview(.event, data).title, "Nächster Termin: a")
		XCTAssertEqual(preview(.event, data).body, "12:00 · Privat · noch 3 h")
		XCTAssertEqual(preview(.dayPlan, data).title, "Heute · 1 Termin · 0 Aufgaben")
		XCTAssertEqual(preview(.overdue, data).title, "Nichts überfällig")
		XCTAssertEqual(preview(.event, try home([])).title, "Kein Termin in Sicht")
	}

	func testZielUeberlebtDenWegDurchDieMitteilung() {
		for target in [ReminderTarget.today, .entry("task:cal:uid")] {
			XCTAssertEqual(ReminderTarget(value: target.value), target)
		}
		XCTAssertNil(ReminderTarget(value: "quatsch"))
	}

	// MARK: – Einstellungen

	private func defaults() -> UserDefaults {
		let name = "hz.test.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: name)!
		addTeardownBlock { defaults.removePersistentDomain(forName: name) }
		return defaults
	}

	func testEinstellungenStandardUndSpeichern() {
		let store = defaults()
		XCTAssertEqual(ReminderSettings.load(from: store), ReminderSettings())
		var changed = ReminderSettings()
		changed.master = true
		changed.eventsOn = false
		changed.eventLead = 30
		changed.dayPlanOn = true
		changed.dayPlanTime = "06:15"
		changed.overdueOn = true
		changed.overdueTime = "18:00"
		changed.sound = false
		changed.calendars = ["privat"]
		changed.categories = ["Hoch"]
		changed.save(to: store)
		XCTAssertEqual(ReminderSettings.load(from: store), changed)
	}

	func testFrueheresOptInBleibtErhalten() {
		let store = defaults()
		store.set(true, forKey: "hz.reminder.enabled")
		XCTAssertTrue(ReminderSettings.load(from: store).master)
		XCTAssertEqual(ReminderSettings.load(from: store).eventLead, 15)
		store.set(60, forKey: "hz.reminder.lead")
		XCTAssertEqual(ReminderSettings.load(from: store).eventLead, 60)
		XCTAssertTrue(ReminderSettings.load(from: store).sound)
		XCTAssertFalse(ReminderSettings.load(from: store).dayPlanOn)
	}
}
