import Foundation

// MARK: – Ausstehende Widget-Aktionen (App Group)

/// Eine Aktion aus einem Widget bzw. einer Live-Aktivität (Aufgabe abhaken,
/// Workflow-Schritt erledigen), deren Server-Aufruf noch läuft.
///
/// Hintergrund: Tippt man auf dem Sperrbildschirm „erledigt" und öffnet sofort
/// die App, kann deren Nachladen schneller sein als der Server-Aufruf des
/// Intents – die App zeigte dann den alten Stand und schrieb ihn sogar zurück
/// in den Widget-Snapshot. Darum trägt der Intent die Aktion vor dem
/// Server-Aufruf hier ein; die App legt sie über jede Serverantwort
/// (`PendingWidgetActions.applying`), bis der Intent sie wieder austrägt.
public struct PendingWidgetAction: Codable, Equatable {
	public enum Kind: String, Codable {
		/// Aufgabe erledigt (`calendarId` + `uid`).
		case task
		/// Workflow-Schritt erledigt (`workflowId` + `stepId`).
		case step
	}

	public var kind: Kind
	/// calendarId bzw. workflowId.
	public var parent: String
	/// uid bzw. stepId.
	public var child: String
	public var createdAt: Date

	public init(kind: Kind, parent: String, child: String, createdAt: Date = Date()) {
		self.kind = kind
		self.parent = parent
		self.child = child
		self.createdAt = createdAt
	}

	public static func task(calendarId: String, uid: String) -> PendingWidgetAction {
		PendingWidgetAction(kind: .task, parent: calendarId, child: uid)
	}

	public static func step(workflowId: String, stepId: String) -> PendingWidgetAction {
		PendingWidgetAction(kind: .step, parent: workflowId, child: stepId)
	}

	/// Gleiche Aktion (ohne Zeitstempel).
	func matches(_ other: PendingWidgetAction) -> Bool {
		kind == other.kind && parent == other.parent && child == other.child
	}
}

/// Liste ausstehender Aktionen samt Überlagerung der Serverdaten.
public struct PendingWidgetActions: Codable, Equatable {
	/// Nach dieser Zeit gilt eine Aktion als verwaist (z. B. Prozess beendet,
	/// bevor der Intent sie austragen konnte) und wird ignoriert.
	public static let maxAge: TimeInterval = 120

	public var actions: [PendingWidgetAction]

	public init(actions: [PendingWidgetAction] = []) {
		self.actions = actions
	}

	public var isEmpty: Bool { actions.isEmpty }

	/// Aktion eintragen (gleiche Aktion ersetzt die alte) und Verwaistes entfernen.
	public mutating func add(_ action: PendingWidgetAction, now: Date = Date()) {
		prune(now: now)
		actions.removeAll { $0.matches(action) }
		actions.append(action)
	}

	/// Aktion austragen.
	public mutating func remove(_ action: PendingWidgetAction) {
		actions.removeAll { $0.matches(action) }
	}

	/// Aktionen älter als `maxAge` entfernen.
	public mutating func prune(now: Date = Date()) {
		actions.removeAll { now.timeIntervalSince($0.createdAt) > Self.maxAge }
	}

	/// Nur noch gültige Aktionen.
	public func live(now: Date = Date()) -> [PendingWidgetAction] {
		actions.filter { now.timeIntervalSince($0.createdAt) <= Self.maxAge }
	}

	// MARK: – Überlagerung

	/// Timeline mit ausstehenden Aufgaben-Erledigungen überlagern.
	public func applying(to home: MainEventsResponse, now: Date = Date()) -> MainEventsResponse {
		let tasks = live(now: now).filter { $0.kind == .task }
		guard !tasks.isEmpty else { return home }
		var home = home
		for p in home.panels.indices {
			for d in home.panels[p].days.indices {
				for i in home.panels[p].days[d].events.indices {
					let ev = home.panels[p].days[d].events[i]
					guard ev.kind == "task", ev.completed != true,
					      tasks.contains(where: { $0.parent == ev.calendarId && $0.child == ev.uid })
					else { continue }
					home.panels[p].days[d].events[i].completed = true
				}
			}
		}
		return home
	}

	/// Workflows mit ausstehenden Schritt-Erledigungen überlagern; leitet
	/// `activeStepId`, `progress` und `completedAt` wie der Server ab
	/// (`derive` in src/server/store/workflowStore.ts).
	public func applying(to workflows: [Workflow], now: Date = Date()) -> [Workflow] {
		let steps = live(now: now).filter { $0.kind == .step }
		guard !steps.isEmpty else { return workflows }
		return workflows.map { wf in
			let doneIds = Set(steps.filter { $0.parent == wf.id }.map(\.child))
			guard wf.steps.contains(where: { doneIds.contains($0.id) && !$0.done }) else { return wf }
			return Self.markingDone(wf, stepIds: doneIds, now: now)
		}
	}

	/// Workflow mit erledigten Schritten (Server-Ableitung nachgebildet).
	static func markingDone(_ wf: Workflow, stepIds: Set<String>, now: Date) -> Workflow {
		let nowMs = Int(now.timeIntervalSince1970 * 1000)
		let steps = wf.steps.map { step in
			guard stepIds.contains(step.id), !step.done else { return step }
			return WorkflowStep(id: step.id, title: step.title, done: true, completedAt: nowMs)
		}
		let total = steps.count
		let done = steps.filter(\.done).count
		let allDone = total > 0 && done == total
		return Workflow(
			id: wf.id, title: wf.title, notes: wf.notes,
			createdAt: wf.createdAt, updatedAt: wf.updatedAt,
			completedAt: allDone ? (wf.completedAt ?? nowMs) : nil,
			activeStepId: steps.first(where: { !$0.done })?.id,
			steps: steps,
			progress: total == 0 ? 0 : Double(done) / Double(total))
	}
}

// MARK: – Persistenz

/// Liest/schreibt `widget-pending.json` im App-Group-Container.
public struct PendingWidgetStore {
	public let directory: URL

	private var fileURL: URL { directory.appendingPathComponent("widget-pending.json") }

	public init(directory: URL) {
		self.directory = directory
	}

	public func load() -> PendingWidgetActions {
		guard let data = try? Data(contentsOf: fileURL),
		      let pending = try? JSONDecoder().decode(PendingWidgetActions.self, from: data)
		else { return PendingWidgetActions() }
		return pending
	}

	/// Laden, ändern, speichern – prozessübergreifend koordiniert.
	public func update(_ change: (inout PendingWidgetActions) -> Void) {
		SharedFile.coordinatedWrite(at: fileURL) {
			var pending = load()
			change(&pending)
			pending.prune()
			if pending.isEmpty {
				try? FileManager.default.removeItem(at: fileURL)
				return
			}
			try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
			guard let data = try? JSONEncoder().encode(pending) else { return }
			try? data.write(to: fileURL, options: .atomic)
		}
	}

	public func add(_ action: PendingWidgetAction) {
		update { $0.add(action) }
	}

	public func remove(_ action: PendingWidgetAction) {
		update { $0.remove(action) }
	}

	public func clear() {
		try? FileManager.default.removeItem(at: fileURL)
	}
}

/// Read-Modify-Write auf Dateien im App-Group-Container, die App und
/// Widget-Extension gleichzeitig ändern können. Auf Apple-Plattformen über
/// `NSFileCoordinator` serialisiert; unter Linux (nur Tests) direkt.
enum SharedFile {
	static func coordinatedWrite(at url: URL, _ body: () -> Void) {
		#if canImport(Darwin)
		var coordinationError: NSError?
		var ran = false
		NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging,
		                               error: &coordinationError) { _ in
			ran = true
			body()
		}
		// Koordination fehlgeschlagen → trotzdem schreiben (wie bisher).
		if !ran { body() }
		#else
		body()
		#endif
	}
}
