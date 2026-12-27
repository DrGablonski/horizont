import Foundation

/// Wohin eine angetippte Mitteilung führt.
public enum ReminderTarget: Equatable, Sendable {
	/// `EventItem.id`, der Eintrag wird auf der Startseite aufgeklappt.
	case entry(String)
	/// Startseite „Jetzt“: heutiger Tag samt Überfälligem.
	case today

	public var value: String {
		switch self {
		case .entry(let id): "entry:\(id)"
		case .today: "today"
		}
	}

	public init?(value: String) {
		if value == "today" {
			self = .today
		} else if value.hasPrefix("entry:") {
			self = .entry(String(value.dropFirst("entry:".count)))
		} else {
			return nil
		}
	}
}

/// Inhalt einer Mitteilung in Bestandteilen. So lässt sich ein erledigter oder
/// gelöschter Eintrag aus einer schon geplanten Mitteilung nehmen, auch ohne
/// die geladenen Daten (Widget-Erweiterung).
public struct ReminderContent: Codable, Equatable, Sendable {
	public struct Line: Codable, Equatable, Sendable {
		/// `EventItem.reminderKey`
		public var key: String
		/// `EventItem.id`
		public var id: String
		public var text: String
	}

	public enum Kind: String, Codable, Sendable {
		case event, dayPlan, overdue
	}

	public var kind: Kind
	/// Nur bei `.event`: Titel und Text stehen fest.
	public var fixedTitle = ""
	public var fixedBody = ""
	/// `.event`: der Termin. `.dayPlan`: Termine. `.overdue`: Aufgaben.
	public var lines: [Line] = []
	/// Nur `.dayPlan`: die offenen Aufgaben (im Text steht nur ihre Zahl).
	public var tasks: [Line] = []

	public var title: String {
		switch kind {
		case .event: fixedTitle
		case .dayPlan: "Heute · \(Self.count(lines.count, "Termin", "Termine")) · \(Self.count(tasks.count, "Aufgabe", "Aufgaben"))"
		case .overdue: lines.count == 1 ? "Eine Aufgabe überfällig" : "\(lines.count) Aufgaben überfällig"
		}
	}

	public var body: String {
		switch kind {
		case .event:
			return fixedBody
		case .dayPlan:
			var rows = lines.prefix(4).map(\.text)
			if lines.count > 4 { rows.append("+ \(Self.count(lines.count - 4, "weiterer Termin", "weitere Termine"))") }
			if !tasks.isEmpty { rows.append(Self.count(tasks.count, "offene Aufgabe", "offene Aufgaben")) }
			return rows.isEmpty ? "Nichts geplant." : rows.joined(separator: "\n")
		case .overdue:
			var rows = lines.prefix(4).map(\.text)
			if lines.count > 4 { rows.append("+ \(lines.count - 4) weitere") }
			return rows.joined(separator: "\n")
		}
	}

	public var target: ReminderTarget {
		if kind != .dayPlan, lines.count == 1 { return .entry(lines[0].id) }
		return .today
	}

	/// Ohne den Eintrag; nil, wenn damit nichts mehr zu melden ist. Der
	/// Tagesplan kommt auch leer („Nichts geplant.“).
	public func removing(key: String) -> ReminderContent? {
		var next = self
		next.lines.removeAll { $0.key == key }
		next.tasks.removeAll { $0.key == key }
		if kind != .dayPlan, next.lines.isEmpty { return nil }
		return next
	}

	private static func count(_ n: Int, _ one: String, _ many: String) -> String {
		"\(n) \(n == 1 ? one : many)"
	}
}

extension EventItem {
	/// Gilt für alle Vorkommen eines Eintrags (Löschen trifft die ganze Serie).
	public var reminderKey: String { Self.reminderKey(calendarId: calendarId, uid: uid) }

	public static func reminderKey(calendarId: String, uid: String) -> String {
		"\(calendarId)\u{1f}\(uid)"
	}
}

extension MainEventsResponse {
	/// Ohne den erledigten oder gelöschten Eintrag.
	public func removingReminderEntry(key: String) -> MainEventsResponse {
		var copy = self
		for panel in copy.panels.indices {
			for day in copy.panels[panel].days.indices {
				copy.panels[panel].days[day].events.removeAll { $0.reminderKey == key }
			}
		}
		return copy
	}
}
