import Foundation

/// Eine geplante lokale Terminerinnerung.
public struct PlannedReminder: Equatable, Sendable {
	public let id: String
	/// `EventItem.id`, damit die Mitteilung ihren Eintrag öffnen kann.
	public let eventID: String
	public let title: String
	public let body: String
	public let fireDate: Date
}

/// Reine Planungslogik (ohne UserNotifications, damit testbar).
public enum ReminderPlan {
	public static let idPrefix = "hz.termin."
	/// iOS behält höchstens 64 ausstehende Meldungen pro App.
	public static let limit = 60
	/// Wählbare Vorlaufzeiten in Minuten (0 = zum Beginn).
	public static let leadOptions = [0, 5, 10, 15, 30, 60, 120, 1440]

	/// Nur vollständige Antworten dürfen vorhandene Erinnerungen ersetzen:
	/// Fällt eine Verbindung aus, fehlen sonst deren Termine.
	public static func isComplete(_ home: MainEventsResponse) -> Bool {
		home.error == nil
	}

	/// Die nächsten Termine mit Uhrzeit, deren Meldezeitpunkt noch bevorsteht.
	public static func plan(home: MainEventsResponse, leadMinutes: Int, now: Date,
	                        timeZone: TimeZone = .current) -> [PlannedReminder] {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "de_DE")
		formatter.timeZone = timeZone
		// Bei einem Tag Vorlauf reicht die Uhrzeit allein nicht.
		formatter.dateFormat = leadMinutes >= 1440 ? "dd.MM., HH:mm" : "HH:mm"

		var seen = Set<String>()
		var result: [PlannedReminder] = []
		for event in home.panels.flatMap(\.days).flatMap(\.events) {
			guard event.kind != "task", !event.allDay else { continue }
			let start = Date(timeIntervalSince1970: Double(event.startMs) / 1000)
			let fireDate = start.addingTimeInterval(-Double(max(0, leadMinutes)) * 60)
			guard fireDate > now else { continue }
			// Mehrtägige Termine stehen an mehreren Tagen in der Antwort.
			let id = "\(idPrefix)\(event.calendarId).\(event.uid).\(event.startMs)"
			guard seen.insert(id).inserted else { continue }
			var body = "Beginnt um \(formatter.string(from: start)) Uhr"
			if let location = event.location, !location.isEmpty { body += " · \(location)" }
			result.append(PlannedReminder(
				id: id, eventID: event.id, title: event.summary, body: body, fireDate: fireDate))
		}
		return Array(result.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit))
	}
}
