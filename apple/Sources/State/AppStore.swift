import HorizontKit
import Foundation
import Observation
import CryptoKit

/// Datenhaltung für Start-, Archiv- und Workflow-Screens.
@MainActor
@Observable
final class AppStore {
	private let client: APIClient

	// Start
	var home: MainEventsResponse?
	var homeError: String?
	var homeBusy = false

	// Archiv
	var archive: ArchiveMonth?
	var archiveError: String?
	var archiveBusy = false

	// Workflows
	var workflows: [Workflow] = []
	var workflowsError: String?
	var workflowsBusy = false

	// Kalender (Timeline-Chips, Einstellungen + Task-Dialog)
	var calendars: [CalendarView] = []
	var calendarsError: String?
	var calendarsLoaded = false

	// Kategorien
	var categories: [TaskCategory] = []

	// Einstellungen
	var connections: [ConnectionView] = []
	var notify: NotifyConfigView?

	// API-Token (Einstellungen „API-Zugang")
	var apiToken: ApiTokenView?
	/// Klartext des zuletzt erzeugten Tokens – wird nur einmal angezeigt.
	var newApiToken: String?

	private let serverBase: String
	private var prefetchStarted = false
	/// Fingerabdruck der Kalender-Sichtbarkeit; Teil des Snapshot-Keys für
	/// home/archive, damit ein Sichtbarkeitswechsel alte Timelines entwertet.
	private var snapshotGen = ""

	/// Hört auf abgeschlossene Widget-Aktionen (Widget-Extension bzw.
	/// Live-Aktivität) und lädt dann neu – so zeigt die App sofort den
	/// Stand vom Sperrbildschirm.
	@ObservationIgnored private var widgetObserver: WidgetActionObserver?

	init(client: APIClient) {
		self.client = client
		self.serverBase = SnapshotStore.key(client.baseURL, client.account ?? "")
		if isCurrent { loadSnapshots() }
		widgetObserver = WidgetBridge.observeActions { [weak self] in
			guard let self else { return }
			Task {
				await self.loadWorkflows()
				await self.loadHome()
			}
		}
	}

	/// Noch laufende Widget-Aktionen aus der App Group.
	private var pendingWidgetActions: PendingWidgetActions {
		WidgetBridge.pendingActions(groupID: AppGroup.id)
	}

	// MARK: – Snapshot (sofortiger Start aus lokalen Dateien)

	/// Zuerst geladene Antworten von der Disk laden → Views zeigen beim Start
	/// sofort Inhalte, prefetchIfNeeded aktualisiert sie im Hintergrund.
	private func loadSnapshots() {
		lastSync = SnapshotStore.load(Date.self, name: "sync", serverBase: serverBase)
		// Kalender zuerst: ihr Sichtbarkeits-Fingerabdruck ist der Snapshot-Key
		// der Timelines (home/archive enthalten nur Termine sichtbarer Kalender).
		calendars = SnapshotStore.load([CalendarView].self, name: "calendars", serverBase: serverBase) ?? []
		snapshotGen = Self.visibilityFingerprint(calendars)
		home = SnapshotStore.load(MainEventsResponse.self, name: "home",
		                          serverBase: serverBase, generation: snapshotGen)
		archive = SnapshotStore.load(ArchiveMonth.self, name: "archive",
		                             serverBase: serverBase, generation: snapshotGen)
		workflows = SnapshotStore.load([Workflow].self, name: "workflows", serverBase: serverBase) ?? []
		// Widget-Aktionen, deren Server-Aufruf noch läuft, gleich mit anzeigen.
		let pending = pendingWidgetActions
		if !pending.isEmpty {
			home = home.map { pending.applying(to: $0) }
			workflows = pending.applying(to: workflows)
		}
		categories = SnapshotStore.load([TaskCategory].self, name: "categories", serverBase: serverBase) ?? []
	}

	private func saveSnapshot<T: Encodable>(_ value: T, name: String, generation: String = "") {
		guard isCurrent else { return }
		SnapshotStore.save(value, name: name, serverBase: serverBase, generation: generation)
	}

	/// Kurzer Hash aus Kalender-IDs + Versteckt-Schaltern (wie der Server-Hash
	/// in SnapshotStore): ändert sich, wenn Termine in der Timeline andere werden.
	private static func visibilityFingerprint(_ calendars: [CalendarView]) -> String {
		let parts = calendars
			.map { "\($0.id):\($0.hidden)" }
			.sorted()
			.joined(separator: ",")
		let digest = SHA256.hash(data: Data(parts.utf8))
		return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
	}

	/// Alle Bereiche einmal parallel laden (einmal pro App-Lebenszeit).
	/// Läuft nach dem Login; dank Snapshots sind die Views derweil schon gefüllt.
	func prefetchIfNeeded() async {
		guard !prefetchStarted else { return }
		prefetchStarted = true
		await withTaskGroup(of: Void.self) { group in
			group.addTask { await self.loadHome() }
			group.addTask { await self.loadArchive() }
			group.addTask { await self.loadWorkflows() }
			group.addTask { await self.loadCalendars() }
			group.addTask { await self.loadCategories() }
		}
	}

	// MARK: – Start

	func loadHome() async {
		homeRequest += 1
		let request = homeRequest
		homeBusy = true
		defer { if request == homeRequest { homeBusy = false } }
		do {
			// Ausstehende Widget-Aktionen überlagern (Sperrbildschirm-Abhaken,
			// dessen Server-Aufruf noch läuft) – sonst springt es kurz zurück.
			let fetched = try await client.mainEvents()
			guard request == homeRequest else { return }
			homeError = fetched.error
			offline = false
			if fetched.error != nil {
				if home == nil || home?.error != nil { home = fetched }
				return
			}
			home = pendingWidgetActions.applying(to: fetched)
			lastSync = Date()
			saveSnapshot(lastSync, name: "sync")
			saveSnapshot(fetched, name: "home", generation: snapshotGen)
			if let home { publishWidgetsHome(home) }
		} catch {
			guard request == homeRequest, !Task.isCancelled else { return }
			if case APIError.network = error { offline = true }
			homeError = error.localizedDescription
		}
	}

	/// Task anlegen und Timeline neu laden. Fehler als String zurück (Dialog zeigt ihn).
	func createTask(summary: String, calendarId: String, category: String?, dueKey: String?) async -> String? {
		do {
			_ = try await client.createTask(summary: summary, calendarId: calendarId,
			                                category: category, dueKey: dueKey)
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Termin anlegen und Timeline neu laden. Fehler als String zurück.
	/// Ein Fehler bleibt ein Fehler: nie still in einen anderen Kalender schreiben.
	func createEvent(summary: String, calendarId: String, dayKey: String,
	                 allDay: Bool, startMs: Int?, endMs: Int? = nil,
	                 endDateKey: String? = nil, recurrence: EventRecurrence? = nil) async -> String? {
		do {
			_ = try await client.createEvent(
				summary: summary, calendarId: calendarId, dayKey: dayKey, allDay: allDay,
				startMs: allDay ? nil : startMs, endMs: endMs,
				endDateKey: endDateKey, recurrence: recurrence)
			await loadHome()
			return nil
		} catch {
			// Kalender inzwischen weg: Liste auffrischen, damit neu gewählt werden kann.
			if error.localizedDescription.contains("Kalender nicht gefunden") { await loadCalendars() }
			return error.localizedDescription
		}
	}

	/// Task bearbeiten und Timeline neu laden. Fehler als String zurück.
	func updateTaskEdit(_ event: EventItem, summary: String, category: String?,
	                    dueKey: String?, clearDue: Bool, clearCategory: Bool) async -> String? {
		// Doppel-Optional: outer nil = unverändert, .some(inner) = explizit setzen (inner nil = entfernen).
		var catChange: String?? = nil
		if clearCategory { catChange = .some(nil) }
		else if category != event.category { catChange = .some(category) }
		var dueChange: String?? = nil
		if clearDue { dueChange = .some(nil) }
		else if dueKey != event.dueKey { dueChange = .some(dueKey) }

		do {
			_ = try await client.updateTask(
				calendarId: event.calendarId, uid: event.uid, summary: summary,
				category: catChange, dueKey: dueChange)
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Termin bearbeiten und Timeline neu laden. Fehler als String zurück.
	func updateEventEdit(_ event: EventItem, summary: String, allDay: Bool,
	                     dayKey: String, startMs: Int?, location: String?,
	                     endMs: Int? = nil, endDateKey: String? = nil) async -> String? {
		do {
			_ = try await client.updateEvent(
				calendarId: event.calendarId, uid: event.uid, summary: summary,
				allDay: allDay, dayKey: dayKey,
				startMs: allDay ? nil : startMs, endMs: allDay ? nil : endMs,
				// Leerer String löscht den Ort; nil würde ihn auf dem Server behalten.
				location: location ?? "", endDateKey: allDay ? endDateKey : nil,
				occurrenceMs: event.recurring == true ? event.startMs : nil)
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	private var isCurrent: Bool { SnapshotStore.activeSession == client.sessionID }
	private var homeRequest = 0
	private var archiveRequest = 0
	private(set) var lastSync: Date?
	private(set) var offline = false
	private var updating = Set<String>()
	private(set) var undoTitle: String?
	private var undoID: UUID?
	private var undoAction: (() -> Void)?

	func refresh() async {
		await withTaskGroup(of: Void.self) { group in
			let month = archive?.monthKey
			group.addTask { await self.loadHome() }
			group.addTask { await self.loadArchive(monthKey: month) }
			group.addTask { await self.loadWorkflows() }
			group.addTask { await self.loadCalendars() }
			group.addTask { await self.loadCategories() }
		}
	}

	func undo() {
		let action = undoAction
		undoID = nil
		undoTitle = nil
		undoAction = nil
		action?()
	}

	/// Erst nach Ablauf der Frist löschen. Eine Neuanlage würde UID und Metadaten verlieren.
	func deleteItem(_ event: EventItem) async {
		guard undoID == nil else {
			homeError = "Bitte die laufende Aktion abwarten."
			return
		}
		let id = UUID()
		undoID = id
		undoTitle = "„\(event.summary)“ wird gelöscht"
		try? await Task.sleep(for: .seconds(5))
		guard undoID == id else { return }
		undo()
		guard !Task.isCancelled, isCurrent else { return }
		do {
			if event.kind == "task" {
				try await client.deleteTask(calendarId: event.calendarId, uid: event.uid)
			} else {
				try await client.deleteEvent(calendarId: event.calendarId, uid: event.uid)
			}
			await reloadEvents()
		} catch {
			homeError = error.localizedDescription
		}
	}

	func toggleTask(_ event: EventItem) async {
		await setCompleted(event, !(event.completed ?? false))
	}

	private func setCompleted(_ event: EventItem, _ completed: Bool) async {
		guard updating.insert(event.id).inserted else { return }
		defer { updating.remove(event.id) }
		do {
			try await client.updateTaskCompleted(
				calendarId: event.calendarId, uid: event.uid, completed: completed)
			if completed && undoID == nil {
				let id = UUID()
				undoID = id
				undoTitle = "„\(event.summary)“ erledigt"
				undoAction = { [weak self] in
					Task { await self?.setCompleted(event, false) }
				}
				Task {
					try? await Task.sleep(for: .seconds(5))
					if undoID == id {
						undoAction = nil
						undo()
					}
				}
			}
			updating.remove(event.id)
			await reloadEvents()
		} catch {
			homeError = error.localizedDescription
			archiveError = error.localizedDescription
		}
	}

	private func reloadEvents() async {
		async let timeline: Void = loadHome()
		await loadArchive(monthKey: archive?.monthKey)
		await timeline
	}

	// MARK: – Archiv

	func loadArchive(monthKey: String? = nil) async {
		archiveRequest += 1
		let request = archiveRequest
		archiveBusy = true
		defer { if request == archiveRequest { archiveBusy = false } }
		do {
			let fetched = try await client.archiveMonth(monthKey)
			guard request == archiveRequest else { return }
			archiveError = fetched.error
			if fetched.error != nil {
				if archive == nil || archive?.error != nil { archive = fetched }
				return
			}
			archive = fetched
			saveSnapshot(fetched, name: "archive", generation: snapshotGen)
		} catch {
			guard request == archiveRequest, !Task.isCancelled else { return }
			archiveError = error.localizedDescription
		}
	}

	// MARK: – Workflows

	func loadWorkflows() async {
		workflowsBusy = true
		defer { workflowsBusy = false }
		do {
			let fetched = try await client.workflows()
			workflows = pendingWidgetActions.applying(to: fetched)
			workflowsError = nil
			saveSnapshot(workflows, name: "workflows")
			publishWidgetsWorkflows()
		} catch {
			workflowsError = error.localizedDescription
		}
	}

	func workflow(_ id: String) -> Workflow? {
		workflows.first { $0.id == id }
	}

	func toggleStep(workflowId: String, stepId: String) async {
		guard let wf = workflow(workflowId),
		      let step = wf.steps.first(where: { $0.id == stepId }) else { return }
		do {
			let updated = try await client.updateStep(
				workflowId: workflowId, stepId: stepId, done: !step.done)
			if let i = workflows.firstIndex(where: { $0.id == workflowId }) {
				workflows[i] = updated
			}
			publishWidgetsWorkflows()
		} catch {
			workflowsError = error.localizedDescription
		}
	}

	func resetWorkflow(_ id: String) async {
		do {
			let updated = try await client.resetWorkflow(workflowId: id)
			replaceWorkflow(updated)
		} catch {
			workflowsError = error.localizedDescription
		}
	}

	/// Workflow anlegen; Erfolg = nil, sonst Fehlertext (Dialog zeigt ihn).
	func createWorkflow(title: String, steps: [String]) async -> String? {
		do {
			_ = try await client.createWorkflow(title: title, steps: steps)
			await loadWorkflows()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Titel/Notizen ändern; Erfolg = nil, sonst Fehlertext.
	func updateWorkflowEdit(_ wf: Workflow, title: String, notes: String) async -> String? {
		do {
			replaceWorkflow(try await client.updateWorkflow(workflowId: wf.id,
			                                             title: title, notes: notes))
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Workflow löschen (optimistisch; bei Fehler neu laden).
	func deleteWorkflow(_ id: String) async {
		workflows.removeAll { $0.id == id }
		do {
			try await client.deleteWorkflow(workflowId: id)
			publishWidgetsWorkflows()
		} catch {
			workflowsError = error.localizedDescription
			await loadWorkflows()
		}
	}

	/// Schritt anhängen; Erfolg = nil, sonst Fehlertext.
	func addStep(workflowId: String, title: String) async -> String? {
		do {
			replaceWorkflow(try await client.addStep(workflowId: workflowId, title: title))
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Schritt umbenennen; Erfolg = nil, sonst Fehlertext.
	func renameStep(workflowId: String, stepId: String, title: String) async -> String? {
		do {
			replaceWorkflow(try await client.setStepTitle(
				workflowId: workflowId, stepId: stepId, title: title))
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Schritt löschen; Erfolg = nil, sonst Fehlertext.
	func deleteStep(workflowId: String, stepId: String) async -> String? {
		do {
			replaceWorkflow(try await client.deleteStep(
				workflowId: workflowId, stepId: stepId))
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Aktualisierte Antwort (enthält immer den ganzen Workflow) an Stelle des alten einfügen.
	private func replaceWorkflow(_ wf: Workflow) {
		if let i = workflows.firstIndex(where: { $0.id == wf.id }) {
			workflows[i] = wf
		} else {
			workflows.insert(wf, at: 0)
		}
		publishWidgetsWorkflows()
	}

	// MARK: – Widgets

	/// Akzentfarbe des aktiven Designs (Widgets lesen den Snapshot mit).
	private var widgetAccent: WidgetSnapshot.Accent {
		WidgetSnapshot.Accent(light: ThemeStore.shared.design.accentLight,
		                      dark: ThemeStore.shared.design.accentDark)
	}

	/// Timeline-Snapshot in die App Group spiegeln (nach loadHome/toggleTask).
	private func publishWidgetsHome(_ home: MainEventsResponse) {
		guard isCurrent else { return }
		WidgetBridge.publish(groupID: AppGroup.id, accent: widgetAccent, home: home)
	}

	/// Workflow-Snapshot in die App Group spiegeln (nach jeder Workflow-Änderung).
	private func publishWidgetsWorkflows() {
		guard isCurrent else { return }
		WidgetBridge.publish(groupID: AppGroup.id, accent: widgetAccent, workflows: workflows)
	}

	// MARK: – Kalender / Kategorien

	/// Kalender (inkl. verborgener) laden und Snapshot-Generation nachziehen;
	/// Fehler einzelner Verbindungen (Response.errors) landen mit in calendarsError.
	func loadCalendars() async {
		do {
			let r = try await client.fetchCalendars()
			guard r.errors.isEmpty else {
				calendarsError = r.errors.joined(separator: " · ")
				return
			}
			calendars = r.calendars
			calendarsError = r.errors.isEmpty ? nil : r.errors.joined(separator: " · ")
		} catch {
			calendarsError = error.localizedDescription
			return
		}
		calendarsLoaded = true
		saveSnapshot(calendars, name: "calendars")
		let gen = Self.visibilityFingerprint(calendars)
		if gen != snapshotGen {
			snapshotGen = gen
			// Bereits geladene Timelines unter neuem Key weitersichern, sonst
			// fehlen sie beim nächsten Start, obwohl sie noch aktuell sind.
			if let home, home.error == nil, homeError == nil { saveSnapshot(home, name: "home", generation: gen) }
			if let archive, archive.error == nil, archiveError == nil { saveSnapshot(archive, name: "archive", generation: gen) }
		}
	}

	/// Sichtbarkeit umschalten (PATCH { hidden: !hidden }); danach Kalender und
	/// Timeline neu laden — die Panels ändern sich mit der Sichtbarkeit.
	func toggleCalendarVisibility(_ id: String) async {
		guard let cal = calendars.first(where: { $0.id == id }) else { return }
		do {
			let updated = try await client.updateCalendar(id: id, patch: ["hidden": !cal.hidden])
			if let i = calendars.firstIndex(where: { $0.id == id }) { calendars[i] = updated }
			calendarsError = nil
		} catch {
			calendarsError = error.localizedDescription
			return
		}
		await withTaskGroup(of: Void.self) { group in
			group.addTask { await self.loadCalendars() }
			group.addTask { await self.loadHome() }
		}
	}

	/// Standardkalender setzen (PATCH { isDefault: true }, entwertet die anderen);
	/// die Timeline bleibt gleich, nur die Kalenderliste braucht den Reload.
	func setDefaultCalendar(_ id: String) async {
		do {
			_ = try await client.updateCalendar(id: id, patch: ["isDefault": true])
			calendarsError = nil
			await loadCalendars()
		} catch {
			calendarsError = error.localizedDescription
		}
	}

	/// Standardkalender entfernen (PATCH { isDefault: false }); neue Einträge
	/// ohne Standardkalender landen dann im Fallback-Ziel (Hauptverbindung).
	func clearDefaultCalendar(_ id: String) async {
		do {
			_ = try await client.updateCalendar(id: id, patch: ["isDefault": false])
			calendarsError = nil
			await loadCalendars()
		} catch {
			calendarsError = error.localizedDescription
		}
	}

	func loadCategories() async {
		do {
			categories = try await client.categories()
			saveSnapshot(categories, name: "categories")
		} catch {}
	}

	/// Ganze Kategorie-Liste ersetzen (wie Web-App); Erfolg = nil, sonst Fehlertext.
	func saveCategories(_ cats: [TaskCategory]) async -> String? {
		do {
			categories = try await client.saveCategories(cats)
			saveSnapshot(categories, name: "categories")
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	// MARK: – Einstellungen

	func loadConnections() async {
		do {
			connections = try await client.connections().connections
		} catch {}
	}

	func testConnection(id: String) async -> TestResult? {
		try? await client.testConnection(id: id)
	}

	/// Ungespeicherte Formularwerte testen (ohne zu speichern).
	func testConnection(url: String, username: String, password: String) async -> TestResult? {
		try? await client.testConnection(url: url, username: username, password: password)
	}

	/// Verbindung anlegen; Erfolg = nil, sonst Fehlertext.
	/// provider = Anbieter-Kennung (z. B. "icloud"); makePrimary = die neue
	/// Verbindung wird sofort Hauptverbindung (bisherige wird Zusatzverbindung).
	/// Lädt Kalender und Timeline nach (neue Quellen, Panel-Cache serverseitig verworfen).
	func createConnection(name: String, url: String, username: String,
	                      password: String, provider: String? = nil,
	                      makePrimary: Bool = false) async -> String? {
		do {
			connections = try await client.createConnection(
				name: name, url: url, username: username, password: password,
				provider: provider,
				role: makePrimary ? "primary" : nil).connections
			await loadCalendars()
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Verbindung ändern; leeres Passwort = gespeichertes behalten. Erfolg = nil, sonst Fehlertext.
	func updateConnection(id: String, name: String, url: String,
	                      username: String, password: String,
	                      provider: String? = nil) async -> String? {
		do {
			connections = try await client.updateConnection(
				id: id, name: name, url: url, username: username,
				password: password.isEmpty ? nil : password,
				provider: provider).connections
			await loadCalendars()
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Verbindung zur Hauptverbindung machen (Rollenwechsel; die bisherige wird
	/// Zusatzverbindung); Erfolg = nil, sonst Fehlertext. Workflows und der
	/// Fallback-Ziel-Kalender hängen an der Rolle → Verbindungen, Kalender und
	/// Timeline neu laden.
	func setPrimaryConnection(_ id: String) async -> String? {
		do {
			_ = try await client.setPrimaryConnection(id: id)
			await loadConnections()
			await loadCalendars()
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Verbindung löschen; Erfolg = nil, sonst Fehlertext. Kalender + Timeline nachladen.
	func deleteConnection(id: String) async -> String? {
		do {
			connections = try await client.deleteConnection(id: id).connections
			await loadCalendars()
			await loadHome()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	func loadNotify() async {
		do {
			notify = try await client.notifyConfig()
		} catch {}
	}

	/// Notify-Konfiguration speichern; leeres token = gespeicherten Wert behalten.
	/// Erfolg = nil, sonst Fehlertext.
	func saveNotify(frequency: NotifyFrequency, time: String, weekday: Int,
	                intervalHours: Int, url: String, token: String, prompt: String,
	                categories: [String]) async -> String? {
		var body: [String: Any] = [
			"frequency": frequency.rawValue,
			"time": time,
			"weekday": weekday,
			"intervalHours": intervalHours,
			"url": url,
			"prompt": prompt,
			"categories": categories
		]
		if !token.isEmpty { body["token"] = token }
		do {
			notify = try await client.saveNotifyConfig(body)
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Testversand mit Formularwerten (leer = gespeicherte Config); Fehler landen im Ergebnis.
	func sendNotifyTest(url: String = "", token: String = "",
	                    prompt: String = "") async -> NotifyTestResult {
		do {
			return try await client.sendNotifyTest(url: url, token: token, prompt: prompt)
		} catch {
			return NotifyTestResult(ok: false, error: error.localizedDescription)
		}
	}

	/// „Jetzt senden": echte offene Tasks verschicken; danach Lauf-Status neu laden.
	func sendNotifyNow() async -> NotifySendResult {
		do {
			let result = try await client.sendNotifyNow()
			await loadNotify()
			return result
		} catch {
			return NotifySendResult(ok: false, error: error.localizedDescription)
		}
	}

	// MARK: – API-Token

	func loadApiToken() async {
		do {
			apiToken = try await client.apiToken()
		} catch {}
	}

	/// Neuen Token erzeugen (Klartext landet in newApiToken); Erfolg = nil, sonst Fehlertext.
	func generateApiToken() async -> String? {
		do {
			let r = try await client.generateApiToken()
			newApiToken = r.token
			await loadApiToken()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Token ablehnen; Erfolg = nil, sonst Fehlertext.
	func revokeApiToken() async -> String? {
		do {
			try await client.revokeApiToken()
			newApiToken = nil
			await loadApiToken()
			return nil
		} catch {
			return error.localizedDescription
		}
	}
}
