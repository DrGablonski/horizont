import HorizontKit
import Foundation
import Observation
import CryptoKit
import AppKit

/// Gemeinsamer Datenstand einer Anmeldung. Datum und Auswahl gehören dem Fenster.
@MainActor
@Observable
final class AppStore {
	private let client: APIClient

	// Start
	var home: MainEventsResponse? {
		didSet {
			guard isCurrent else { return }
			// Der Zähler zeigt, was heute ansteht: heute fällig, überfällig oder
			// ohne Datum. Spätere Aufgaben würden ihn dauerhaft stehen lassen.
			let count = home?.panels.flatMap(\.days)
				.filter { $0.dayKey == home?.todayKey }.flatMap(\.events)
				.filter { $0.kind == "task" && $0.completed != true }.count ?? 0
			NSApp.dockTile.badgeLabel = count == 0 ? nil : String(count)
		}
	}
	var homeError: String?
	var homeBusy = false

	/// Erfolgreiche Änderungen entwerten Monatsansichten und laufende Suchen.
	private(set) var revision = 0
	var actionError: String?
	var connectionsError: String?
	var categoriesError: String?
	var notifyError: String?
	var apiTokenError: String?
	private var calendarRequest = 0
	private var workflowRequest = 0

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
	/// die Agenda, damit ein Sichtbarkeitswechsel alte Timelines entwertet.
	private var snapshotGen = ""

	/// Hört auf abgeschlossene Widget-Aktionen (Widget-Extension bzw.
	/// Live-Aktivität) und lädt dann neu – so zeigt die App sofort den
	/// Stand vom Sperrbildschirm.
	@ObservationIgnored private var widgetObserver: WidgetActionObserver?

	init(client: APIClient) {
		self.client = client
		self.serverBase = SnapshotStore.key(client.baseURL, client.account ?? "")
		if AppLaunch.usesMock { return }
		if isCurrent { loadSnapshots() }
		widgetObserver = WidgetBridge.observeActions { [weak self] in
			guard let self else { return }
			Task {
				await self.loadWorkflows()
				await self.reloadEvents()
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
		// der Timelines (die Agenda enthalten nur Termine sichtbarer Kalender).
		calendars = SnapshotStore.load([CalendarView].self, name: "calendars", serverBase: serverBase) ?? []
		snapshotGen = Self.visibilityFingerprint(calendars)
		home = SnapshotStore.load(MainEventsResponse.self, name: "home",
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
		await refresh()
	}

	func calendarMonth(_ month: String) async throws -> ArchiveMonth {
		try await client.calendarMonth(month)
	}

	func search(_ term: String) async throws -> CalendarResults {
		try await client.calendarSearch(term)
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
			home = AppLaunch.usesMock ? fetched : pendingWidgetActions.applying(to: fetched)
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
	/// Ohne `dueKey` hat die Aufgabe keine Fälligkeit.
	func createTask(summary: String, calendarId: String, category: String?, dueKey: String?) async -> String? {
		do {
			_ = try await client.createTask(summary: summary, calendarId: calendarId,
			                                category: category, dueKey: dueKey, withoutDue: dueKey == nil)
			await reloadEvents()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Termin anlegen und Timeline neu laden. Fehler als String zurück.
	/// Ein Fehler bleibt ein Fehler: nie still in einen anderen Kalender schreiben.
	func createEvent(summary: String, calendarId: String, dayKey: String,
	                 allDay: Bool, startMs: Int?, endMs: Int? = nil,
	                 endDateKey: String? = nil, recurrence: EventRecurrence? = nil,
	                 location: String? = nil) async -> String? {
		do {
			_ = try await client.createEvent(
				summary: summary, calendarId: calendarId, dayKey: dayKey, allDay: allDay,
				startMs: allDay ? nil : startMs, location: location, endMs: endMs,
				endDateKey: endDateKey, recurrence: recurrence)
			await reloadEvents()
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
			await reloadEvents()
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
			await reloadEvents()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	private var isCurrent: Bool { SnapshotStore.activeSession == client.sessionID }
	private var homeRequest = 0
	private(set) var lastSync: Date?
	private(set) var offline = false
	private var updating = Set<String>()
	private(set) var lastCompleted: EventItem?
	private var undoTimeout: Task<Void, Never>?

	func refresh() async {
		async let workflows: Void = loadWorkflows()
		async let categories: Void = loadCategories()
		await loadCalendars()
		await reloadEvents()
		_ = await (workflows, categories)
	}

	func undo() {
		guard let task = lastCompleted else { return }
		dismissUndo()
		Task { await setCompleted(task, false) }
	}

	func dismissUndo() {
		undoTimeout?.cancel()
		lastCompleted = nil
	}

	/// Die Rückfrage im Fenster bestätigt die Löschung. Ein offener Hinweis
	/// zum Abhaken einer anderen Aufgabe darf sie nicht blockieren.
	func deleteItem(_ event: EventItem) async {
		guard isCurrent || AppLaunch.usesMock, updating.insert(event.id).inserted else { return }
		defer { updating.remove(event.id) }
		actionError = nil
		do {
			if event.kind == "task" {
				try await client.deleteTask(calendarId: event.calendarId, uid: event.uid)
			} else {
				try await client.deleteEvent(calendarId: event.calendarId, uid: event.uid)
			}
			if lastCompleted?.id == event.id { dismissUndo() }
			await reloadEvents()
		} catch {
			actionError = "„\(event.summary)“ konnte nicht gelöscht werden. \(error.localizedDescription)"
		}
	}

	func toggleTask(_ event: EventItem) async {
		await setCompleted(event, !(event.completed ?? false))
	}

	private func setCompleted(_ event: EventItem, _ completed: Bool) async {
		guard isCurrent || AppLaunch.usesMock, updating.insert(event.id).inserted else { return }
		defer { updating.remove(event.id) }
		actionError = nil
		do {
			try await client.updateTaskCompleted(
				calendarId: event.calendarId, uid: event.uid, completed: completed)
			guard isCurrent || AppLaunch.usesMock else { return }
			if completed {
				dismissUndo()
				lastCompleted = event
				undoTimeout = Task { [weak self] in
					do { try await Task.sleep(for: .seconds(10)) } catch { return }
					self?.lastCompleted = nil
				}
			} else if lastCompleted?.id == event.id {
				dismissUndo()
			}
			updating.remove(event.id)
			await reloadEvents()
		} catch {
			actionError = "„\(event.summary)“ konnte nicht geändert werden. \(error.localizedDescription)"
		}
	}

	private func reloadEvents() async {
		revision += 1
		await loadHome()
	}

	// MARK: – Workflows

	func loadWorkflows() async {
		workflowRequest += 1
		let request = workflowRequest
		workflowsBusy = true
		defer { if request == workflowRequest { workflowsBusy = false } }
		do {
			let fetched = try await client.workflows()
			guard request == workflowRequest else { return }
			workflows = AppLaunch.usesMock ? fetched : pendingWidgetActions.applying(to: fetched)
			workflowsError = nil
			saveSnapshot(workflows, name: "workflows")
			publishWidgetsWorkflows()
		} catch {
			guard request == workflowRequest, !Task.isCancelled else { return }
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
			replaceWorkflow(updated)
		} catch {
			actionError = error.localizedDescription
		}
	}

	func resetWorkflow(_ id: String) async {
		do {
			let updated = try await client.resetWorkflow(workflowId: id)
			replaceWorkflow(updated)
		} catch {
			actionError = error.localizedDescription
		}
	}

	private(set) var createdWorkflowID: String?

	/// Workflow anlegen; Erfolg = nil, sonst Fehlertext (Dialog zeigt ihn).
	func createWorkflow(title: String, steps: [String]) async -> String? {
		do {
			let created = try await client.createWorkflow(title: title, steps: steps)
			replaceWorkflow(created)
			createdWorkflowID = created.id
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

	func deleteWorkflow(_ id: String) async {
		do {
			try await client.deleteWorkflow(workflowId: id)
			workflows.removeAll { $0.id == id }
			workflowsChanged()
		} catch {
			actionError = error.localizedDescription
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
		workflowsChanged()
	}

	private func workflowsChanged() {
		workflowRequest += 1
		workflowsBusy = false
		workflowsError = nil
		revision += 1
		saveSnapshot(workflows, name: "workflows")
		publishWidgetsWorkflows()
	}

	// MARK: – Widgets

	/// Akzentfarbe (Widgets lesen den Snapshot mit).
	private var widgetAccent: WidgetSnapshot.Accent {
		WidgetSnapshot.Accent(light: ThemeStore.accentLight,
		                      dark: ThemeStore.accentDark)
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
		calendarRequest += 1
		let request = calendarRequest
		do {
			let r = try await client.fetchCalendars()
			guard request == calendarRequest else { return }
			guard r.errors.isEmpty else {
				calendarsError = r.errors.joined(separator: " · ")
				return
			}
			calendars = r.calendars
			calendarsError = nil
		} catch {
			guard request == calendarRequest, !Task.isCancelled else { return }
			calendarsError = error.localizedDescription
			return
		}
		calendarsLoaded = true
		saveSnapshot(calendars, name: "calendars")
		let gen = Self.visibilityFingerprint(calendars)
		if gen != snapshotGen {
			snapshotGen = gen
			// Ein älterer Stand darf nie mit der neuen Sichtbarkeit gesichert werden.
			homeRequest += 1
			homeBusy = false
			revision += 1
		}
	}

	func setCalendarPreference(_ id: String, hidden: Bool? = nil, writeDisabled: Bool? = nil) async throws {
		var patch: [String: Any] = [:]
		if let hidden { patch["hidden"] = hidden }
		if let writeDisabled { patch["writeDisabled"] = writeDisabled }
		if hidden == true || writeDisabled == true { patch["isDefault"] = false }
		_ = try await client.updateCalendar(id: id, patch: patch)
		await loadCalendars()
		await reloadEvents()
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
			categoriesError = nil
			saveSnapshot(categories, name: "categories")
		} catch {
			guard !Task.isCancelled else { return }
			categoriesError = error.localizedDescription
		}
	}

	/// Ganze Kategorie-Liste ersetzen (wie Web-App); Erfolg = nil, sonst Fehlertext.
	func saveCategories(_ cats: [TaskCategory]) async -> String? {
		do {
			categories = try await client.saveCategories(cats)
			saveSnapshot(categories, name: "categories")
			await reloadEvents()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	// MARK: – Einstellungen

	func loadConnections() async {
		do {
			connections = try await client.connections().connections
			connectionsError = nil
		} catch {
			connectionsError = error.localizedDescription
		}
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
			await refresh()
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
			await refresh()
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
			await refresh()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Verbindung löschen; Erfolg = nil, sonst Fehlertext. Kalender + Timeline nachladen.
	func deleteConnection(id: String) async -> String? {
		do {
			connections = try await client.deleteConnection(id: id).connections
			await refresh()
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	func loadNotify() async {
		do {
			notify = try await client.notifyConfig()
			notifyError = nil
		} catch {
			notifyError = error.localizedDescription
		}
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
			apiTokenError = nil
		} catch {
			apiTokenError = error.localizedDescription
		}
	}

	/// Neuen Token erzeugen (Klartext landet in newApiToken); Erfolg = nil, sonst Fehlertext.
	func generateApiToken() async -> String? {
		guard apiToken != nil, apiTokenError == nil else { return "Zugangsstatus zuerst neu laden." }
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
