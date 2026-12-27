import AppKit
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
		case workflow

		var id: String {
			switch self {
			case .create(let event, _, _, _): return event ? "event" : "task"
			case .workflow: return "workflow"
			}
		}
	}

	/// Was gerade zu sehen ist. Ändert es sich, verlässt man die aufgeklappte Kachel.
	struct Place: Equatable {
		let section: Section
		let period: Period
		let date: Date
		let query: String
	}

	/// Rückmeldung nach dem Anlegen. Aufgaben ohne Fälligkeit haben keinen Tag.
	struct Saved {
		let id = UUID()
		let day: Date?
	}

	var section: Section = .horizon
	let landscape: LandscapeTravel
	/// Blättert die Startseite, den Kalender und die Workflows.
	let pager, calendarPager, workflowPager: PeriodPager
	var period: Period {
		get { Period.allCases[pager.goal] }
		set { pager.go(to: Period.allCases.firstIndex(of: newValue) ?? 1) }
	}
	/// Gewählter Tag im Kalender. Andere Tage öffnet `show`, damit die Seite mitblättert.
	private(set) var date = Date()
	var weekly = false
	var query = ""
	private(set) var workflowID: String?
	/// Reihenfolge der Liste, danach blättern die Workflows.
	private(set) var workflowOrder: [String] = []
	var hiddenCalendars = Set<String>()
	var reloadID = 0
	var searchRequest = 0
	var sheet: Sheet?
	var saved: Saved?
	/// Aufgeklappter Eintrag samt Entwurf.
	private(set) var editor: EntryEditor?
	/// Eintrag, dessen Löschung noch bestätigt werden muss.
	var deleteCandidate: EventItem?
	var place: Place { Place(section: section, period: period, date: date, query: query) }
	var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	var targetDay: Date { section == .calendar && !isSearching ? date : .now }

	init() {
		let landscape = LandscapeTravel()
		self.landscape = landscape
		pager = PeriodPager(start: 1, travel: landscape)
		calendarPager = PeriodPager(start: 0, travel: landscape)
		workflowPager = PeriodPager(start: 0, travel: landscape)
		pager.limits = { 0...2 }
		calendarPager.onTurn = { [weak self] pages in
			guard let self else { return }
			date = day(date, movedBy: pages)
		}
		workflowPager.limits = { [weak self] in
			guard let self else { return 0...0 }
			let goal = workflowPager.goal
			guard let index = workflowIndex else { return goal...goal }
			return (goal - index)...(goal + workflowOrder.count - 1 - index)
		}
		workflowPager.onTurn = { [weak self] pages in
			guard let self, let index = workflowIndex, workflowOrder.indices.contains(index + pages) else { return }
			workflowID = workflowOrder[index + pages]
		}
	}

	func select(_ next: Section) {
		query = ""
		section = next
		period = .now
	}

	func isIncluded(_ calendarId: String) -> Bool { !hiddenCalendars.contains(calendarId) }

	func newTask(on date: Date? = nil) { sheet = .create(event: false, date: date ?? targetDay) }
	func newEvent(on date: Date) { sheet = .create(event: true, date: date) }
	func newWorkflow() { sheet = .workflow }

	func selectWorkflow(_ id: String) {
		openWorkflow(id)
		select(.workflows)
	}

	// MARK: – Aufgeklappter Eintrag

	static func slot(_ dayKey: String, _ event: EventItem) -> String { "\(dayKey).\(event.id)" }

	/// Klappt den Eintrag auf, sobald der bisherige gespeichert ist.
	func open(_ event: EventItem, slot: String, store: AppStore) async {
		guard editor?.slot != slot else { return }
		if await !finishEditing(store), let editor {
			guard !editor.shown else { return }
			// Die alte Kachel ist nicht zu sehen und darf andere Einträge nicht blockieren.
			report(editor, to: store)
		}
		let next = EntryEditor(event: event, slot: slot, place: place)
		Self.open[ObjectIdentifier(self)] = (next, store)
		animate { editor = next }
	}

	/// Speichert und klappt zu. Bei einem Fehler bleibt die Kachel offen.
	@discardableResult
	func finishEditing(_ store: AppStore) async -> Bool {
		guard let current = editor else { return true }
		guard await current.save(store) else { return false }
		if editor === current { cancelEditing() }
		return true
	}

	/// Wie `finishEditing`, meldet Fehler aber auch außerhalb der Kachel.
	func leaveEditor(_ store: AppStore) async {
		guard let current = editor else { return }
		if await !finishEditing(store) { report(current, to: store) }
	}

	/// Offene Entwürfe aller Fenster, gespeichert wird vor dem Beenden der App.
	private static var open: [ObjectIdentifier: (editor: EntryEditor, store: AppStore)] = [:]

	static var hasUnsavedEntries: Bool { open.values.contains { $0.editor.hasChanges } }

	static func saveOpenEntries() async -> Bool {
		var saved = true
		for (id, entry) in open {
			if await entry.editor.save(entry.store) { open[id] = nil } else { saved = false }
		}
		return saved
	}

	func cancelEditing() {
		Self.open[ObjectIdentifier(self)] = nil
		animate { editor = nil }
	}

	private func report(_ editor: EntryEditor, to store: AppStore) {
		guard let error = editor.error else { return }
		store.actionError = "„\(editor.event.summary)“ wurde nicht gespeichert. \(error)"
	}

	private func animate(_ change: () -> Void) {
		let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		withAnimation(reduced ? nil : .snappy(duration: 0.2), change)
	}

	// MARK: – Seiten im Kalender

	private var unit: Calendar.Component { weekly ? .weekOfYear : .month }

	private func day(_ day: Date, movedBy pages: Int) -> Date {
		pages == 0 ? day : CalendarGrid.calendar.date(byAdding: unit, value: pages, to: day) ?? day
	}

	/// Gewählter Tag auf einer Kalenderseite.
	func calendarDay(at page: Int) -> Date { day(date, movedBy: page - calendarPager.goal) }

	func show(_ day: Date) {
		let calendar = CalendarGrid.calendar
		var pages = 0
		if let from = calendar.dateInterval(of: unit, for: date)?.start,
		   let to = calendar.dateInterval(of: unit, for: day)?.start {
			pages = calendar.dateComponents([unit], from: from, to: to).value(for: unit) ?? 0
		}
		date = day
		calendarPager.jump(by: pages)
	}

	/// Liegt der Tag auf der gezeigten Kalenderseite?
	func calendarShows(_ day: Date) -> Bool {
		CalendarGrid.calendar.isDate(day, equalTo: date, toGranularity: unit)
	}

	// MARK: – Seiten der Workflows

	private var workflowIndex: Int? { workflowID.flatMap { workflowOrder.firstIndex(of: $0) } }

	func workflowID(at page: Int) -> String? {
		guard let index = workflowIndex.map({ $0 + page - workflowPager.goal }),
		      workflowOrder.indices.contains(index) else { return nil }
		return workflowOrder[index]
	}

	func openWorkflow(_ id: String) {
		let from = workflowIndex
		workflowID = id
		if let from, let to = workflowIndex { workflowPager.jump(by: to - from) }
	}

	/// Übernimmt die Liste. Gewählt ist immer ein vorhandener Workflow, eine
	/// bestehende Auswahl (z. B. aus der Suche) bleibt.
	func updateWorkflows(_ ids: [String]) {
		workflowOrder = ids
		if workflowIndex == nil { workflowID = ids.first }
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
