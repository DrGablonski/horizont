import Foundation

/// Wiederholung beim Anlegen eines Termins (`EventCreateInput.recurrence`).
public enum EventRecurrence: String, CaseIterable, Identifiable, Sendable {
	case daily, weekly, monthly, yearly

	public var id: String { rawValue }

	public var label: String {
		switch self {
		case .daily: return "Täglich"
		case .weekly: return "Wöchentlich"
		case .monthly: return "Monatlich"
		case .yearly: return "Jährlich"
		}
	}
}

/// Zeitraum eines Termins im Editor, gemeinsam für Mac, iPhone und iPad.
///
/// `start`/`end` behalten auch bei „Ganztägig“ ihre Uhrzeit, damit Umschalten
/// nichts verliert. Ganztägig zählen nur die Tage; `end` ist dann der letzte
/// Tag (einschließlich).
public struct EventDraft: Equatable, Sendable {
	public static let defaultDuration: TimeInterval = 3600

	public private(set) var start: Date
	public var end: Date
	public var allDay: Bool {
		didSet { if allDay { normalizeAllDayEnd() } }
	}
	public var calendar: Calendar

	/// Neuer Termin: Dauer zunächst eine Stunde.
	public init(start: Date, allDay: Bool = false, calendar: Calendar = .current) {
		let minute = Date(timeIntervalSince1970: (start.timeIntervalSince1970 / 60).rounded(.down) * 60)
		self.start = minute
		self.end = minute.addingTimeInterval(Self.defaultDuration)
		self.allDay = allDay
		self.calendar = calendar
		if allDay { normalizeAllDayEnd() }
	}

	/// Bestehender Termin: die Dauer bleibt erhalten.
	public init(startMs: Int, endMs: Int, allDay: Bool, calendar: Calendar = .current) {
		let from = Date(timeIntervalSince1970: Double(startMs) / 1000)
		let to = Date(timeIntervalSince1970: Double(endMs) / 1000)
		self.allDay = allDay
		self.calendar = calendar
		if allDay {
			// Mitte des Tages statt Mitternacht: unempfindlich gegen Sommerzeit und
			// eine abweichende Server-Zeitzone. `endMs` ist exklusiv.
			let halfDay: TimeInterval = 12 * 3600
			let first = from.addingTimeInterval(halfDay)
			let last = max(first, to.addingTimeInterval(-halfDay))
			// Sinnvolle Uhrzeiten, falls „Ganztägig“ ausgeschaltet wird.
			self.start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: first) ?? first
			self.end = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: last) ?? last
		} else {
			self.start = from
			self.end = to > from ? to : from.addingTimeInterval(Self.defaultDuration)
		}
	}

	/// Beginn verschieben; das Ende wandert mit (gleiche Dauer bzw. Tagesanzahl).
	public mutating func setStart(_ newStart: Date) {
		if allDay {
			let days = calendar.dateComponents(
				[.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: newStart)).day ?? 0
			start = newStart
			end = calendar.date(byAdding: .day, value: days, to: end) ?? newStart
		} else {
			let duration = end > start ? end.timeIntervalSince(start) : Self.defaultDuration
			start = newStart
			end = newStart.addingTimeInterval(duration)
		}
	}

	/// Ein Ende um Punkt Mitternacht zählt ganztägig zum Vortag – auch der
	/// Picker soll dann den letzten belegten Tag zeigen.
	private mutating func normalizeAllDayEnd() {
		if end > start, end == calendar.startOfDay(for: end) { end = end.addingTimeInterval(-1) }
	}

	/// Meldung bei ungültigem Ende, sonst nil.
	public var validationError: String? {
		if allDay {
			return calendar.startOfDay(for: end) < calendar.startOfDay(for: start)
				? "Das Ende darf nicht vor dem Beginn liegen." : nil
		}
		return end <= start ? "Das Ende muss nach dem Beginn liegen." : nil
	}

	public var dayKey: String { key(start) }
	/// Letzter Tag (einschließlich) – nur für Ganztagstermine.
	public var endDateKey: String? { allDay ? key(end) : nil }
	public var startMs: Int? { allDay ? nil : ms(start) }
	public var endMs: Int? { allDay ? nil : ms(end) }

	private func ms(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

	/// yyyy-MM-dd im gregorianischen Kalender, unabhängig von den Regionseinstellungen.
	private func key(_ date: Date) -> String {
		var gregorian = Calendar(identifier: .gregorian)
		gregorian.timeZone = calendar.timeZone
		let c = gregorian.dateComponents([.year, .month, .day], from: date)
		return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
	}
}
