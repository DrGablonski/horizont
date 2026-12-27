#if canImport(UIKit) && os(iOS)
import Foundation
import HorizontKit

/// Was Kachel und Eingabezeile vom Datenstand einer App brauchen. Die
/// `AppStore`-Klassen von iPhone und iPad erfüllen das; `@Observable` sorgt
/// dafür, dass die Ansichten Änderungen mitbekommen.
///
/// Die schreibenden Methoden liefern nil bei Erfolg, sonst den Fehlertext, und
/// laden danach die Listen neu.
@MainActor
public protocol EntryStore: AnyObject {
	var calendars: [CalendarView] { get }
	var categories: [TaskCategory] { get }
	var home: MainEventsResponse? { get }

	func loadCalendars() async
	func loadCategories() async

	/// Ohne `dueKey` hat die Aufgabe keine Fälligkeit. Ohne `calendarId` wählt der Server.
	func createTask(summary: String, calendarId: String?, category: String?, dueKey: String?) async -> String?
	func createEvent(summary: String, calendarId: String?, dayKey: String,
	                 allDay: Bool, startMs: Int?, endMs: Int?,
	                 endDateKey: String?, recurrence: EventRecurrence?, location: String?) async -> String?
	func updateTaskEdit(_ event: EventItem, summary: String, category: String?,
	                    dueKey: String?, clearDue: Bool, clearCategory: Bool) async -> String?
	func updateEventEdit(_ event: EventItem, summary: String, allDay: Bool,
	                     dayKey: String, startMs: Int?, location: String?,
	                     endMs: Int?, endDateKey: String?) async -> String?
	func toggleTask(_ event: EventItem) async
	/// Sofort löschen, die Rückfrage hat die Oberfläche schon gestellt.
	func deleteEntry(_ event: EventItem) async -> String?
}

extension EntryStore {
	/// Kalender, in die neue Aufgaben oder Termine geschrieben werden können.
	public func entryCalendars(forTasks tasks: Bool) -> [CalendarView] {
		let component = tasks ? "VTODO" : "VEVENT"
		return calendars.filter { calendar in
			!calendar.hidden && calendar.itemWriteRestriction == nil
				&& (calendar.supportedComponents.isEmpty
					|| calendar.supportedComponents.contains { $0.uppercased() == component })
		}
	}

	/// Standardkalender, sonst der einzige der Hauptverbindung.
	public func suggestedCalendar(forTasks tasks: Bool) -> CalendarView? {
		let eligible = entryCalendars(forTasks: tasks)
		let primary = eligible.filter { $0.role == "primary" }
		return eligible.first(where: \.isDefault) ?? (primary.count == 1 ? primary.first : nil)
	}
}

extension CalendarView {
	public var itemWriteRestriction: String? {
		if writeDisabled { return "Schreibschutz in den Einstellungen aktiviert." }
		if !writable { return "Die Kalenderverbindung gewährt nur Lesezugriff." }
		return nil
	}
}

extension EventItem {
	public func itemWriteRestriction(in calendars: [CalendarView]) -> String? {
		guard let calendar = calendars.first(where: { $0.id == calendarId }) else {
			return "Schreibrechte für diesen Kalender sind derzeit nicht verfügbar."
		}
		return calendar.itemWriteRestriction
	}

	public var taskDueDate: Date? {
		if let dueMs { return Self.itemDate(dueMs) }
		return dueKey.flatMap(Fmt.dayKey)
	}

	public var itemCompleted: Bool { completed ?? (completedAt != nil) }

	public static func itemDate(_ milliseconds: Int) -> Date {
		Date(timeIntervalSince1970: Double(milliseconds) / 1000)
	}
}
#endif
