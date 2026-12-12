import Foundation

// MARK: – Widget-Snapshot (App → Widgets über die App Group)

/// Plattformunabhängiger Snapshot für die Widgets (iPhone, iPad, macOS).
///
/// Die App schreibt ihn nach jeder Datenänderung in den App-Group-Container
/// (siehe `WidgetBridge`); die Widget-Extension liest ihn und rendert daraus.
/// Bewusst nur Foundation – die Datei muss auch unter Linux (`swift test`)
/// bauen. Der Server sortiert überfällige und undatierte Aufgaben bereits in
/// den heutigen Tag (`src/server/lib/panels.ts`); `overdue` kommt nur vom
/// Server, die App markiert es nicht selbst.
public struct WidgetSnapshot: Codable, Equatable {
	/// Ein Timeline-Eintrag (Termin oder Aufgabe) für die Widgets.
	public struct Item: Codable, Equatable, Identifiable {
		public var id: String
		public var uid: String
		public var calendarId: String
		public var summary: String
		/// "YYYY-MM-DD" – der Tag, an dem der Eintrag in der Timeline steht
		/// (überfällige Aufgaben stehen dort im heutigen Tag).
		public var dayKey: String
		public var startMs: Int
		public var endMs: Int
		public var allDay: Bool
		public var isTask: Bool
		public var completed: Bool
		public var overdue: Bool
		/// Kalenderfarbe ("#RRGGBB"); nil = keine Angabe.
		public var colorHex: String?

		public init(id: String, uid: String, calendarId: String, summary: String,
		            dayKey: String, startMs: Int, endMs: Int, allDay: Bool,
		            isTask: Bool, completed: Bool, overdue: Bool, colorHex: String? = nil) {
			self.id = id
			self.uid = uid
			self.calendarId = calendarId
			self.summary = summary
			self.dayKey = dayKey
			self.startMs = startMs
			self.endMs = endMs
			self.allDay = allDay
			self.isTask = isTask
			self.completed = completed
			self.overdue = overdue
			self.colorHex = colorHex
		}
	}

	/// Ein offener Workflow (Fortschritt) für die Widgets.
	public struct Flow: Codable, Equatable, Identifiable {
		public var id: String
		public var title: String
		public var doneSteps: Int
		public var totalSteps: Int
		public var activeStepId: String?
		public var activeStepTitle: String?

		public init(id: String, title: String, doneSteps: Int, totalSteps: Int,
		            activeStepId: String? = nil, activeStepTitle: String? = nil) {
			self.id = id
			self.title = title
			self.doneSteps = doneSteps
			self.totalSteps = totalSteps
			self.activeStepId = activeStepId
			self.activeStepTitle = activeStepTitle
		}
	}

	/// Akzentfarbe als sRGB-Wert (Hell-/Dunkel-Zweig), wie im Theme-Store.
	public struct Accent: Codable, Equatable {
		public var light: UInt64
		public var dark: UInt64

		public init(light: UInt64, dark: UInt64) {
			self.light = light
			self.dark = dark
		}
	}

	public var generatedAt: Date
	public var items: [Item]
	/// Nur offene Workflows (completedAt == nil).
	public var workflows: [Flow]
	public var accent: Accent
	/// Fehlerhinweis nach fehlgeschlagener Widget-Aktion (App Intents);
	/// nil = kein Fehler – gelungene Aktionen löschen ihn.
	public var notice: String?

	public init(generatedAt: Date, items: [Item], workflows: [Flow],
	            accent: Accent, notice: String? = nil) {
		self.generatedAt = generatedAt
		self.items = items
		self.workflows = workflows
		self.accent = accent
		self.notice = notice
	}

	// MARK: – Standard-Snapshots

	/// Leerer Snapshot (Standard-Akzent „Amber") – Fallback, wenn noch nichts
	/// von der App geschrieben wurde.
	public static var empty: WidgetSnapshot {
		WidgetSnapshot(generatedAt: Date(), items: [], workflows: [],
		               accent: Accent(light: 0xB4761F, dark: 0xF0A65A), notice: nil)
	}

	/// Realistische Beispieldaten (heute + kommende Tage, ein Workflow) für
	/// Vorschau/Placeholder der Widgets.
	public static var sample: WidgetSnapshot {
		let calendar = Calendar.current
		let now = Date()
		func key(offset: Int) -> String {
			dayKey(for: calendar.date(byAdding: .day, value: offset, to: now) ?? now,
			       calendar: calendar)
		}
		func ms(offset: Int, hour: Int = 0, minute: Int = 0) -> Int {
			let base = calendar.date(byAdding: .day, value: offset, to: now) ?? now
			let stamped = calendar.date(bySettingHour: hour, minute: minute, second: 0,
			                            of: base) ?? base
			return Int(stamped.timeIntervalSince1970 * 1000)
		}
		func task(id: String, summary: String, offset: Int, completed: Bool = false,
		          overdue: Bool = false, colorHex: String = "#059669") -> Item {
			Item(id: "task:cal:\(id)", uid: id, calendarId: "cal", summary: summary,
			     dayKey: key(offset: offset), startMs: ms(offset: offset),
			     endMs: ms(offset: offset) + 1, allDay: true, isTask: true,
			     completed: completed, overdue: overdue, colorHex: colorHex)
		}

		let todayKey = key(offset: 0)
		let items: [Item] = [
			Item(id: "event:cal:1", uid: "1", calendarId: "cal", summary: "Team-Sync",
			     dayKey: todayKey, startMs: ms(offset: 0, hour: 9),
			     endMs: ms(offset: 0, hour: 10), allDay: false, isTask: false,
			     completed: false, overdue: false, colorHex: "#2563EB"),
			Item(id: "event:cal:2", uid: "2", calendarId: "cal", summary: "Mathe-Nachhilfe",
			     dayKey: todayKey, startMs: ms(offset: 0, hour: 16, minute: 30),
			     endMs: ms(offset: 0, hour: 18), allDay: false, isTask: false,
			     completed: false, overdue: false, colorHex: "#2563EB"),
			task(id: "3", summary: "Arbeitsblatt abgeben", offset: 0),
			task(id: "4", summary: "Steuererklärung vorbereiten", offset: 0,
			     overdue: true, colorHex: "#DC2626"),
			task(id: "5", summary: "Treppenhaus geputzt", offset: 0,
			     completed: true, colorHex: "#7C3AED"),
			Item(id: "event:cal:6", uid: "6", calendarId: "cal", summary: "Zahnarzt",
			     dayKey: key(offset: 1), startMs: ms(offset: 1, hour: 11),
			     endMs: ms(offset: 1, hour: 12), allDay: false, isTask: false,
			     completed: false, overdue: false, colorHex: "#DB2777"),
			Item(id: "event:cal:7", uid: "7", calendarId: "cal", summary: "Geburtstag Mama",
			     dayKey: key(offset: 2), startMs: ms(offset: 2),
			     endMs: ms(offset: 2) + 86_400_000, allDay: true, isTask: false,
			     completed: false, overdue: false, colorHex: "#DB2777"),
			task(id: "8", summary: "Geschenk einpacken", offset: 2, colorHex: "#DB2777"),
			task(id: "9", summary: "Ölwechsel terminieren", offset: 4, colorHex: "#15803D")
		]
		let workflows = [
			Flow(id: "wf-1", title: "Wochenplan", doneSteps: 1, totalSteps: 4,
			     activeStepId: "step-2", activeStepTitle: "Termine sammeln")
		]
		return WidgetSnapshot(generatedAt: now, items: items, workflows: workflows,
		                      accent: Accent(light: 0xB4761F, dark: 0xF0A65A), notice: nil)
	}

	// MARK: – Aktualisieren aus den App-Daten

	/// Items aus allen Panels/Tagen ab `home.todayKey` übernehmen (Vergangenheit
	/// entfällt – die Widgets zeigen heute + Zukunft). Erledigt-Status der
	/// Aufgaben kommt vom Server (`completed`), `overdue` nur vom Server.
	public mutating func apply(home: MainEventsResponse) {
		var seen = Set<String>()   // (id, dayKey) – mehrtägige Events stehen pro Tag einmal
		var result: [Item] = []
		for panel in home.panels {
			for day in panel.days where day.dayKey >= home.todayKey {
				for ev in day.events where !seen.contains("\(ev.id)|\(day.dayKey)") {
					seen.insert("\(ev.id)|\(day.dayKey)")
					result.append(Item(
						id: ev.id, uid: ev.uid, calendarId: ev.calendarId,
						summary: ev.summary, dayKey: day.dayKey,
						startMs: ev.startMs, endMs: ev.endMs, allDay: ev.allDay,
						isTask: ev.kind == "task", completed: ev.completed == true,
						overdue: ev.overdue == true, colorHex: ev.calendarColor))
				}
			}
		}
		items = result
		generatedAt = Date()
		notice = nil
	}

	/// Alle offenen Workflows in Flows wandeln (erledigte entfallen).
	public mutating func apply(workflows: [Workflow]) {
		self.workflows = workflows.filter { $0.completedAt == nil }.map { Self.flow($0) }
		notice = nil
	}

	/// Einzelnen Workflow ersetzen/einfügen; ist er erledigt, entfernen.
	public mutating func apply(workflow: Workflow) {
		if let i = self.workflows.firstIndex(where: { $0.id == workflow.id }) {
			if workflow.completedAt != nil {
				self.workflows.remove(at: i)
			} else {
				self.workflows[i] = Self.flow(workflow)
			}
		} else if workflow.completedAt == nil {
			self.workflows.insert(Self.flow(workflow), at: 0)
		}
	}

	/// Aufgabe als erledigt markieren (lokale Spiegelung einer Widget-Aktion).
	public mutating func markTaskCompleted(calendarId: String, uid: String) {
		for i in items.indices
		where items[i].isTask && items[i].calendarId == calendarId && items[i].uid == uid {
			items[i].completed = true
		}
	}

	private static func flow(_ wf: Workflow) -> Flow {
		Flow(id: wf.id, title: wf.title,
		     doneSteps: wf.steps.filter(\.done).count,
		     totalSteps: wf.steps.count,
		     activeStepId: wf.activeStepId,
		     activeStepTitle: wf.activeStepId.flatMap { aid in
			     wf.steps.first { $0.id == aid }?.title
		     })
	}

	/// Inhaltsgleich (ohne `generatedAt`).
	func sameContent(as other: WidgetSnapshot) -> Bool {
		items == other.items && workflows == other.workflows
			&& accent == other.accent && notice == other.notice
	}

	/// Erledigt-Markierung einer Aufgabe zurücknehmen (Rollback nach
	/// fehlgeschlagener Widget-Aktion).
	public mutating func markTaskOpen(calendarId: String, uid: String) {
		for i in items.indices
		where items[i].isTask && items[i].calendarId == calendarId && items[i].uid == uid {
			items[i].completed = false
		}
	}

	/// Schritt eines Workflows optimistisch als erledigt markieren (der
	/// Server-Stand folgt per `apply(workflow:)`). Aktiver Schritt rückt auf
	/// den nächsten bekannten – den kennt der Snapshot nicht, daher leer.
	public mutating func markStepDone(workflowId: String, stepId: String) {
		guard let i = workflows.firstIndex(where: { $0.id == workflowId }),
		      workflows[i].activeStepId == stepId else { return }
		workflows[i].doneSteps = min(workflows[i].doneSteps + 1, workflows[i].totalSteps)
		workflows[i].activeStepId = nil
		workflows[i].activeStepTitle = nil
	}

	/// Flow ersetzen (Rollback); nil-Flows bleiben unberührt.
	public mutating func restore(flow: Flow?) {
		guard let flow, let i = workflows.firstIndex(where: { $0.id == flow.id }) else { return }
		workflows[i] = flow
	}

	// MARK: – Abfragen für die Widgets

	/// Tag-Key ("YYYY-MM-DD") für ein Datum in einem Kalender.
	public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
		let c = calendar.dateComponents([.year, .month, .day], from: date)
		func pad(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
		return "\(c.year ?? 0)-\(pad(c.month ?? 0))-\(pad(c.day ?? 0))"
	}

	/// Einträge für den heutigen Tag: Termine von heute, dazu offene Aufgaben
	/// mit Fälligkeit heute oder früher (überfällig/undatiert) und heute erledigte
	/// Aufgaben. Sortierung: Termine mit Uhrzeit (nach Startzeit), dann ganztägige,
	/// dann Aufgaben (offene vor erledigten).
	public func todayItems(_ todayKey: String) -> [Item] {
		let list = items.filter { item in
			!item.isTask && item.dayKey == todayKey
			|| item.isTask && !item.completed && item.dayKey <= todayKey
			|| item.isTask && item.completed && item.dayKey == todayKey
		}
		return list.sorted { a, b in
			let (ra, rb) = (todayRank(a), todayRank(b))
			if ra != rb { return ra < rb }
			if a.isTask && a.completed != b.completed { return !a.completed }
			if a.startMs != b.startMs { return a.startMs < b.startMs }
			if a.summary != b.summary { return a.summary < b.summary }
			return a.id < b.id
		}
	}

	private func todayRank(_ item: Item) -> Int {
		item.isTask ? 2 : (item.allDay ? 1 : 0)
	}

	/// Alle offenen Aufgaben (über alle Horizonte), je (calendarId, uid) nur
	/// einmal. Sortierung: überfällige zuerst, dann nach dayKey.
	public func openTasks(_ todayKey: String) -> [Item] {
		// Erst sortieren, dann deduplizieren – so überlebt die beste Variante
		// (überfällig vor undatiert vor zukünftigen) je (calendarId, uid).
		let sorted = items.filter { $0.isTask && !$0.completed }.sorted { a, b in
			if a.overdue != b.overdue { return a.overdue }
			if a.dayKey != b.dayKey { return a.dayKey < b.dayKey }
			return a.id < b.id
		}
		var seen = Set<String>()
		return sorted.filter { seen.insert("\($0.calendarId):\($0.uid)").inserted }
	}

	/// Kommende Einträge (dayKey nach `todayKey`, unerledigt), nach Tag sortiert;
	/// ganztägige vor Terminen mit Uhrzeit.
	public func upcoming(after todayKey: String) -> [Item] {
		items.filter { $0.dayKey > todayKey && !$0.completed }
			.sorted { a, b in
				if a.dayKey != b.dayKey { return a.dayKey < b.dayKey }
				if a.allDay != b.allDay { return a.allDay }
				if a.startMs != b.startMs { return a.startMs < b.startMs }
				return a.id < b.id
			}
	}
}

// MARK: – Persistenz in der App Group

/// Liest/schreibt `widget-snapshot.json` im App-Group-Container.
public struct WidgetStore {
	public let directory: URL

	private var fileURL: URL { directory.appendingPathComponent("widget-snapshot.json") }

	public init(directory: URL) {
		self.directory = directory
	}

	public func load() -> WidgetSnapshot? {
		guard let data = try? Data(contentsOf: fileURL) else { return nil }
		return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
	}

	public func save(_ snapshot: WidgetSnapshot) {
		try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		guard let data = try? JSONEncoder().encode(snapshot) else { return }
		try? data.write(to: fileURL, options: .atomic)
	}

	public func clear() {
		try? FileManager.default.removeItem(at: fileURL)
	}

	/// Laden (oder `.empty`), ändern, speichern – prozessübergreifend
	/// koordiniert (App und Widget-Extension schreiben beide).
	///
	/// Rückgabe: true, wenn sich der Inhalt geändert hat (`generatedAt` zählt
	/// nicht) – nur dann lohnt ein Neuladen der Widget-Timelines. Unverändertes
	/// wird nicht geschrieben; eine vorhandene, aber unlesbare Datei wird
	/// ersetzt.
	@discardableResult
	public func update(_ change: (inout WidgetSnapshot) -> Void) -> Bool {
		var changed = false
		SharedFile.coordinatedWrite(at: fileURL) {
			let old = load()
			var snapshot = old ?? .empty
			change(&snapshot)
			if let old, old.sameContent(as: snapshot) { return }
			save(snapshot)
			changed = true
		}
		return changed
	}
}