import HorizontKit
import SwiftUI

/// Auswahl und Entwürfe sind fensterlokal. Alle Fenster verwenden dieselben Daten.
@MainActor
@Observable
final class MacNavigation {
	enum Section: String, CaseIterable, Identifiable {
		case horizon = "Horizont"
		case calendar = "Kalender"
		case workflows = "Workflows"

		var id: String { rawValue }
	}

	/// Zeitraum der Startseite.
	enum Period: String, CaseIterable {
		case past = "Vergangenheit"
		case now = "Jetzt"
		case future = "Zukunft"

		/// Kennung des Bereichs in der API.
		var panelID: String {
			switch self {
			case .past: return "past"
			case .now: return "now"
			case .future: return "future"
			}
		}
	}

	enum Sheet: Identifiable {
		/// Ohne `date` startet eine Aufgabe ohne Fälligkeit.
		case create(event: Bool, date: Date?, title: String = "", exactTime: Bool = false)
		case detail(EventItem)
		case edit(EventItem)
		case workflow

		var id: String {
			switch self {
			case .create(let event, _, _, _): return event ? "event" : "task"
			case .detail(let item): return "detail." + item.id
			case .edit(let item): return "edit." + item.id
			case .workflow: return "workflow"
			}
		}
	}

	/// Rückmeldung nach dem Anlegen. Aufgaben ohne Fälligkeit haben keinen Tag.
	struct Saved {
		let id = UUID()
		let day: Date?
	}

	var section: Section = .horizon
	let pager = PeriodPager()
	var period: Period {
		get { Period.allCases[pager.goal] }
		set { pager.go(to: Period.allCases.firstIndex(of: newValue) ?? 1) }
	}
	var date = Date()
	var weekly = false
	var query = ""
	var workflowID: String?
	var hiddenCalendars = Set<String>()
	var reloadID = 0
	var searchRequest = 0
	var sheet: Sheet?
	var saved: Saved?
	var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	var targetDay: Date { section == .calendar && !isSearching ? date : .now }

	func select(_ next: Section) {
		query = ""
		section = next
		period = .now
	}

	func isIncluded(_ calendarId: String) -> Bool { !hiddenCalendars.contains(calendarId) }

	func showDetail(_ event: EventItem) { sheet = .detail(event) }
	func newTask(on date: Date? = nil) { sheet = .create(event: false, date: date ?? targetDay) }
	func newEvent(on date: Date) { sheet = .create(event: true, date: date) }
	func newWorkflow() { sheet = .workflow }

	func selectWorkflow(_ id: String) {
		workflowID = id
		select(.workflows)
	}
}

private struct NavigationKey: FocusedValueKey {
	typealias Value = MacNavigation
}

extension FocusedValues {
	var navigation: MacNavigation? {
		get { self[NavigationKey.self] }
		set { self[NavigationKey.self] = newValue }
	}
}

/// Menübefehle wirken nur auf das aktive Hauptfenster.
struct MacCommands: Commands {
	@FocusedValue(\.navigation) private var nav
	@Environment(\.openWindow) private var openWindow

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			Button("Neue Aufgabe") { nav?.newTask() }.keyboardShortcut("n").disabled(nav == nil)
			Button("Neuer Termin") {
				if let nav { nav.newEvent(on: nav.targetDay) }
			}.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(nav == nil)
			Button("Neuer Workflow") { nav?.newWorkflow() }
				.keyboardShortcut("n", modifiers: [.command, .control]).disabled(nav == nil)
			Divider()
			Button("Neues Fenster") { openWindow(id: "main") }
				.keyboardShortcut("n", modifiers: [.command, .option])
		}
		CommandMenu("Navigation") {
			Button("Horizont") { nav?.select(.horizon) }.keyboardShortcut("1")
			Button("Kalender") { nav?.select(.calendar) }.keyboardShortcut("2")
			Button("Workflows") { nav?.select(.workflows) }.keyboardShortcut("3")
			Divider()
			Button("Suchen …") { nav?.searchRequest += 1 }.keyboardShortcut("f")
			Button("Aktualisieren") { nav?.reloadID += 1 }.keyboardShortcut("r")
		}
	}
}
