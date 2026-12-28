#if canImport(UIKit) && os(iOS)
import HorizontKit
import Observation
import SwiftUI

/// Wo man gerade ist: Bereich, Zeitraum, Kalendertag, Suche, Workflow. Wie
/// `MacNavigation` auf dem Mac.
@MainActor
@Observable
final class HorizonNavigation {
	enum Section: String, CaseIterable, Identifiable {
		case horizon = "Horizont"
		case calendar = "Kalender"
		case workflows = "Workflows"

		var id: String { rawValue }
		var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }

		/// Nachbarbereich. An den Enden gibt es keinen, es geht nicht im Kreis.
		func neighbor(_ offset: Int) -> Section? {
			let next = index + offset
			return Self.allCases.indices.contains(next) ? Self.allCases[next] : nil
		}
	}

	/// Zeitraum der Startseite.
	enum Period: String, CaseIterable {
		case past = "Vergangenheit"
		case now = "Jetzt"
		case future = "Zukunft"

		/// Kennung des Bereichs in der API.
		var panelID: String {
			switch self {
			case .past: "past"
			case .now: "now"
			case .future: "future"
			}
		}
	}

	enum Sheet: Identifiable {
		case newEntry(EntryComposer.Request)
		case settings
		/// Ohne Workflow entsteht ein neuer.
		case workflow(Workflow?)

		var id: String {
			switch self {
			case .newEntry: "entry"
			case .settings: "settings"
			case .workflow(let workflow): "workflow.\(workflow?.id ?? "neu")"
			}
		}
	}

	/// Rückmeldung nach dem Anlegen. Aufgaben ohne Fälligkeit haben keinen Tag.
	struct Saved {
		let id = UUID()
		let day: Date?
	}

	/// Was gerade zu sehen ist. Ändert es sich, verlässt man die aufgeklappte Kachel.
	struct Place: Equatable {
		let section: Section
		let period: Period
		let date: Date
		let query: String
	}

	private static let sectionKey = "hz.section"

	private(set) var section: Section {
		didSet {
			UserDefaults.standard.set(section.rawValue, forKey: Self.sectionKey)
			sectionPager.go(to: section.index)
		}
	}
	let landscape: LandscapeTravel
	/// Stelle zwischen den Bereichen: Reiterstrich und Berge folgen ihr.
	let sectionPager: PeriodPager
	/// Versatz der Eingabezeile unter dem Finger.
	var barShift = 0.0
	/// Richtung des letzten Wischs zwischen den Bereichen: 1 weiter, -1 zurück.
	var slide = 1
	/// Entwurf der Eingabezeile von Startseite und Kalender.
	let entryDraft = EntryComposer.Draft()
	/// Angefangene Schritte je Workflow.
	var stepDrafts: [String: String] = [:]
	/// Blättern Startseite, Kalender und Workflows.
	let pager, calendarPager, workflowPager: PeriodPager
	var period: Period {
		get { Period.allCases[pager.goal] }
		set { pager.go(to: Period.allCases.firstIndex(of: newValue) ?? 1) }
	}
	/// Gewählter Tag im Kalender. Andere Tage öffnet `show`, damit die Seite mitblättert.
	private(set) var date = Date()
	var weekly = false
	var query = ""
	/// Das Suchfeld ersetzt die Reiter.
	var showsSearch = false
	private(set) var workflowID: String?
	/// Reihenfolge der Liste, danach blättern die Workflows.
	private(set) var workflowOrder: [String] = []
	/// Nur vorübergehend ausgeblendet; die Sichtbarkeit auf dem Server bleibt.
	var hiddenCalendars = Set<String>()
	/// Steigt bei „Aktualisieren“.
	var reloadID = 0
	/// Steigt, wenn die Startseite an den Anfang springen soll.
	private(set) var topRequest = 0
	var sheet: Sheet?
	var saved: Saved?

	var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	var place: Place { Place(section: section, period: period, date: date, query: query) }
	/// Vorgabe der Eingabezeile.
	var targetDay: Date { section == .calendar ? date : .now }

	init() {
		let landscape = LandscapeTravel()
		self.landscape = landscape
		pager = PeriodPager(start: 1, travel: landscape)
		calendarPager = PeriodPager(start: 0, travel: landscape)
		workflowPager = PeriodPager(start: 0, travel: landscape)
		let stored = UserDefaults.standard.string(forKey: Self.sectionKey).flatMap(Section.init) ?? .horizon
		sectionPager = PeriodPager(start: stored.index, travel: landscape)
		sectionPager.limits = { 0...(Section.allCases.count - 1) }
		section = stored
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
		closeSearch()
		section = next
		period = .now
	}

	/// Startseite „Jetzt“ von oben, ohne Kalenderfilter: Tagesplan und
	/// Überfälliges stehen dort.
	func showToday() {
		select(.horizon)
		hiddenCalendars.removeAll()
		topRequest += 1
	}

	func closeSearch() {
		query = ""
		showsSearch = false
	}

	func isIncluded(_ calendarId: String) -> Bool { !hiddenCalendars.contains(calendarId) }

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
#endif
