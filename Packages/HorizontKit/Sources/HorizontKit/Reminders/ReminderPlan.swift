import Foundation

/// Eine geplante lokale Mitteilung.
public struct PlannedReminder: Equatable, Sendable {
	public let id: String
	public let content: ReminderContent
	public let fireDate: Date

	public var title: String { content.title }
	public var body: String { content.body }
}

/// Reine Planungslogik (ohne UserNotifications, damit testbar).
///
/// Die Mac-App prüft laufend, was fällig ist (`ReminderEngine`). iOS-Apps laufen
/// nicht dauerhaft, deshalb entstehen hier alle Mitteilungen im Voraus.
public enum ReminderPlan {
	/// Gemeinsamer Anfang aller geplanten Mitteilungen.
	public static let idPrefix = "hz.n."
	/// Kennungen früherer Versionen, werden beim Planen entfernt.
	public static let legacyPrefixes = ["hz.termin."]
	/// iOS behält höchstens 64 ausstehende Mitteilungen pro App.
	public static let limit = 60
	/// So viele Tage im Voraus entstehen Tagesplan und Überfälliges.
	public static let digestDays = 7
	/// Terminmeldung noch bis 30 Min nach der Sollzeit (wie am Mac).
	static let eventGrace: TimeInterval = 30 * 60
	/// Tagesplan/Überfällig noch bis 3 h nach der Sollzeit.
	static let digestGrace: TimeInterval = 3 * 3600
	/// Abstand für Nachgeholtes. Erneutes Planen davor ersetzt nur.
	static let catchUpDelay: TimeInterval = 5
	/// Die Startseite reicht bis 32 Tage nach ihrem heutigen Tag.
	static let coveredDays = 32

	/// Nur vollständige Antworten dürfen vorhandene Erinnerungen ersetzen:
	/// Fällt eine Verbindung aus, fehlen sonst deren Termine.
	public static func isComplete(_ home: MainEventsResponse) -> Bool {
		home.error == nil
	}

	/// Alles, was ab jetzt zu melden ist, das Früheste zuerst. Termine, Tagesplan
	/// und Überfälliges teilen sich das Kontingent in zeitlicher Reihenfolge.
	/// `delivered` sind Kennungen, die nicht noch einmal kommen dürfen.
	public static func plan(home: MainEventsResponse, settings: ReminderSettings, now: Date,
	                        delivered: Set<String> = [], calendar: Calendar = .current) -> [PlannedReminder] {
		guard settings.master else { return [] }
		let builder = Builder(home: home, settings: settings, calendar: calendar)
		var result: [PlannedReminder] = []

		func add(_ id: String, at: Date, grace: TimeInterval, _ content: (Date) -> ReminderContent?) {
			var fire = at
			if at <= now {
				guard now.timeIntervalSince(at) <= grace else { return }
				fire = now.addingTimeInterval(catchUpDelay)
			}
			guard !delivered.contains(id), let content = content(fire) else { return }
			result.append(PlannedReminder(id: id, content: content, fireDate: fire))
		}

		if settings.eventsOn {
			var seen = Set<String>()
			for event in builder.timedEvents {
				let start = Date(timeIntervalSince1970: Double(event.startMs) / 1000)
				// Vorlauf in der ID: Nach einer neuen Einstellung darf derselbe
				// Termin noch einmal melden.
				let id = "\(idPrefix)ev.\(event.reminderKey).\(event.startMs).\(settings.eventLead)"
				// Mehrtägige Termine stehen an mehreren Tagen in der Antwort.
				guard Double(event.endMs) / 1000 > now.timeIntervalSince1970, seen.insert(id).inserted else { continue }
				add(id, at: start.addingTimeInterval(-Double(max(0, settings.eventLead)) * 60), grace: eventGrace) {
					builder.event(event, at: $0)
				}
			}
		}

		let today = calendar.startOfDay(for: now)
		let lastCovered = builder.date(home.todayKey).flatMap {
			calendar.date(byAdding: .day, value: coveredDays, to: $0)
		}
		for offset in 0..<digestDays {
			guard let day = calendar.date(byAdding: .day, value: offset, to: today),
			      lastCovered.map({ day <= $0 }) ?? false else { continue }
			let key = builder.key(day)
			if settings.dayPlanOn, let at = builder.time(settings.dayPlanTime, on: day) {
				add("\(idPrefix)plan.\(key)", at: at, grace: digestGrace) { _ in builder.dayPlan(day) }
			}
			if settings.overdueOn, let at = builder.time(settings.overdueTime, on: day) {
				add("\(idPrefix)overdue.\(key)", at: at, grace: digestGrace) { _ in builder.overdue(day) }
			}
		}

		return Array(result.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit))
	}

	// MARK: – Vorschau (Knöpfe in den Einstellungen)

	public enum Preview: CaseIterable, Sendable {
		case test, event, dayPlan, overdue
	}

	/// Was „Testen“ sofort schickt, mit denselben Filtern und Texten.
	public static func preview(_ kind: Preview, home: MainEventsResponse?, settings: ReminderSettings,
	                           now: Date, calendar: Calendar = .current) -> ReminderContent {
		func note(_ title: String, _ body: String) -> ReminderContent {
			ReminderContent(kind: .event, fixedTitle: title, fixedBody: body)
		}
		if kind == .test { return note("Horizont", "Mitteilungen sind eingeschaltet.") }
		guard let home else { return note("Horizont", "Keine Daten vom Server.") }
		let builder = Builder(home: home, settings: settings, calendar: calendar)
		switch kind {
		case .test:
			return note("Horizont", "Mitteilungen sind eingeschaltet.")
		case .event:
			let ms = Int(now.timeIntervalSince1970 * 1000)
			guard let next = builder.timedEvents.filter({ $0.startMs > ms }).min(by: { $0.startMs < $1.startMs }) else {
				return note("Kein Termin in Sicht", "Es steht kein Termin mit Uhrzeit an.")
			}
			var content = builder.event(next, at: now)
			content.fixedTitle = "Nächster Termin: \(next.summary)"
			return content
		case .dayPlan:
			return builder.dayPlan(calendar.startOfDay(for: now))
		case .overdue:
			return builder.overdue(calendar.startOfDay(for: now))
				?? note("Nichts überfällig", "Alle Aufgaben sind im Zeitplan.")
		}
	}

	// MARK: – Texte

	private struct Builder {
		let settings: ReminderSettings
		let calendar: Calendar
		private let days: [DayGroup]
		/// Offene Aufgaben, jede einmal, nach den Filtern.
		private let openTasks: [EventItem]
		private let clock, shortDate, dayKey: DateFormatter

		init(home: MainEventsResponse, settings: ReminderSettings, calendar: Calendar) {
			self.settings = settings
			self.calendar = calendar
			days = home.panels.flatMap(\.days)
			var seen = Set<String>()
			openTasks = days.flatMap(\.events).filter {
				$0.kind == "task" && $0.completed != true
					&& settings.allows(calendar: $0.calendarId) && settings.allows(category: $0.category)
					&& seen.insert($0.reminderKey).inserted
			}
			func formatter(_ format: String, _ locale: String = "de_DE") -> DateFormatter {
				let f = DateFormatter()
				f.locale = Locale(identifier: locale)
				f.calendar = Calendar(identifier: .gregorian)
				f.timeZone = calendar.timeZone
				f.dateFormat = format
				return f
			}
			clock = formatter("HH:mm")
			shortDate = formatter("dd.MM.")
			dayKey = formatter("yyyy-MM-dd", "en_US_POSIX")
		}

		func key(_ day: Date) -> String { dayKey.string(from: day) }
		func date(_ key: String) -> Date? { dayKey.date(from: key).map(calendar.startOfDay(for:)) }

		/// „HH:MM“ am Tag, nil bei ungültigem Wert.
		func time(_ value: String, on day: Date) -> Date? {
			let parts = value.split(separator: ":", omittingEmptySubsequences: false)
			guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
			      (0...23).contains(hour), (0...59).contains(minute) else { return nil }
			return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
		}

		private func clockTime(_ ms: Int) -> String {
			clock.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
		}

		var timedEvents: [EventItem] {
			days.flatMap(\.events).filter {
				$0.kind != "task" && !$0.allDay && settings.allows(calendar: $0.calendarId)
			}
		}

		private func line(_ event: EventItem, _ text: String) -> ReminderContent.Line {
			.init(key: event.reminderKey, id: event.id, text: text)
		}

		/// Erinnerung vor einem Termin, wie sie zur Zeit `at` lautet.
		func event(_ event: EventItem, at: Date) -> ReminderContent {
			let start = Date(timeIntervalSince1970: Double(event.startMs) / 1000)
			let minutes = Int((start.timeIntervalSince(at) / 60).rounded())
			var when = clock.string(from: start)
			if !calendar.isDate(start, inSameDayAs: at) { when = "\(shortDate.string(from: start)), \(when)" }
			var parts = [when, event.calendarName, Self.remaining(minutes)]
			if let location = event.location, !location.isEmpty { parts.append(location) }
			return ReminderContent(
				kind: .event, fixedTitle: (minutes <= 0 ? "Läuft jetzt: " : "Gleich: ") + event.summary,
				fixedBody: parts.joined(separator: " · "), lines: [line(event, event.summary)])
		}

		/// Termine des Tages und alles, was an ihm offen ist: fällig, überfällig
		/// oder ohne Datum (wie „Heute“ auf der Startseite).
		func dayPlan(_ day: Date) -> ReminderContent {
			var seen = Set<String>()
			let events = days.filter { $0.dayKey == key(day) }.flatMap(\.events)
				.filter { $0.kind != "task" && settings.allows(calendar: $0.calendarId) && seen.insert($0.id).inserted }
			let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
			let tasks = openTasks.filter { task in
				if let ms = task.dueMs { return Double(ms) / 1000 < next.timeIntervalSince1970 }
				if let due = task.dueKey { return due <= key(day) }
				return true
			}
			return ReminderContent(
				kind: .dayPlan,
				lines: events.map { line($0, "\($0.allDay ? "ganztags" : clockTime($0.startMs)) · \($0.summary)") },
				tasks: tasks.map { line($0, $0.summary) })
		}

		/// Was an diesem Tag überfällig ist; nil, wenn nichts.
		func overdue(_ day: Date) -> ReminderContent? {
			let dayStart = day.timeIntervalSince1970
			func dueTime(_ task: EventItem) -> TimeInterval? {
				if let ms = task.dueMs { return Double(ms) / 1000 }
				return task.dueKey.flatMap(date)?.timeIntervalSince1970
			}
			let list = openTasks.compactMap { task in dueTime(task).map { (task: task, due: $0) } }
				.filter { $0.due < dayStart }
				.sorted { ($0.due, $0.task.summary) < ($1.due, $1.task.summary) }
			guard !list.isEmpty else { return nil }
			return ReminderContent(kind: .overdue, lines: list.map { entry in
				var text = "• \(entry.task.summary)"
				if let due = entry.task.dueKey.flatMap(date) { text += " · fällig \(shortDate.string(from: due))" }
				return line(entry.task, text)
			})
		}

		/// „noch 12 Min“ / „jetzt“ für Meldungstexte.
		private static func remaining(_ minutes: Int) -> String {
			if minutes <= 0 { return "jetzt" }
			if minutes < 60 { return "noch \(minutes) Min" }
			let hours = Double(minutes) / 60
			return hours == hours.rounded()
				? "noch \(Int(hours)) h" : "noch \(String(format: "%.1f", hours)) h"
		}
	}
}

/// Merkzettel gegen Doppelmeldungen: Kennung → Sollzeit (Sekunden seit 1970).
/// Ein Eintrag mit vergangener Sollzeit gilt als zugestellt.
public enum ReminderLog {
	/// Ältere Einträge sind zur Dopplungsprüfung unnütz.
	static let maxAge: TimeInterval = 14 * 86_400

	public static func delivered(_ log: [String: TimeInterval], now: Date) -> Set<String> {
		Set(log.filter { $0.value <= now.timeIntervalSince1970 }.keys)
	}

	/// Zugestelltes behalten, Künftiges durch das frisch Geplante ersetzen.
	public static func update(_ log: [String: TimeInterval], scheduled: [PlannedReminder],
	                          now: Date) -> [String: TimeInterval] {
		let time = now.timeIntervalSince1970
		var next = log.filter { $0.value <= time && $0.value >= time - maxAge }
		for reminder in scheduled { next[reminder.id] = reminder.fireDate.timeIntervalSince1970 }
		return next
	}

	/// Ausstehende Kennungen, die weg müssen. Was gerade fällig wurde, bleibt
	/// stehen, sonst verschwände es kurz vor der Zustellung.
	public static func stale(pending: [String], planned: Set<String>,
	                         log: [String: TimeInterval], now: Date) -> [String] {
		let prefixes = [ReminderPlan.idPrefix] + ReminderPlan.legacyPrefixes
		let time = now.timeIntervalSince1970
		return pending.filter { id in
			guard prefixes.contains(where: id.hasPrefix), !planned.contains(id) else { return false }
			guard let due = log[id] else { return true }
			return due > time || time - due > 5
		}
	}
}
