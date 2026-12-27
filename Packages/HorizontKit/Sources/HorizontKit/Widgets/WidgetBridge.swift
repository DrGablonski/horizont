#if canImport(WidgetKit) && canImport(Security)
import Foundation
import WidgetKit
import notify

// MARK: – Brücke zwischen App (und App Intents im Widget) und den Widgets

/// Versorgung der Widgets über die App Group:
/// – `publish` schreibt Snapshots nach jeder Datenänderung und lädt die
///   Timelines neu,
/// – `saveCredentials`/`signOut` teilen (oder entziehen) Login + Server-URL mit
///   der Widget-Extension, damit deren App Intents selbst speichern können,
/// – `completeTask`/`completeStep` führen Aktionen aus Widget-Intents aus.
///
/// Nur auf Apple-Plattformen (WidgetKit + Security).
public enum WidgetBridge {
	/// Schlüssel für die Server-URL in den App-Group-Defaults.
	private static let serverURLKey = "widget.serverURL"
	/// Merker „abgemeldet" in den App-Group-Defaults (siehe `publish`).
	private static let signedOutKey = "widget.signedOut"
	/// Keychain-Konten der geteilten Zugangsdaten (bewusst eigene Namen, damit
	/// `logout` der App ohne accessGroup sie nicht versehentlich löscht).
	private static let usernameAccount = "widget.username"
	private static let passwordAccount = "widget.password"
	/// Hinweis, den die Widgets nach fehlgeschlagener Aktion zeigen.
	private static let failureNotice = "Nicht gespeichert – bitte App öffnen"

	// MARK: – Snapshot-Versorgung

	/// Store im Container der App Group; nil, wenn die Group nicht erreichbar ist.
	public static func store(groupID: String) -> WidgetStore? {
		guard let url = containerURL(groupID: groupID) else { return nil }
		return WidgetStore(directory: url)
	}

	/// Ausstehende Widget-Aktionen im Container der App Group.
	public static func pendingStore(groupID: String) -> PendingWidgetStore? {
		guard let url = containerURL(groupID: groupID) else { return nil }
		return PendingWidgetStore(directory: url)
	}

	/// Ausstehende Widget-Aktionen (leer ohne App Group) – die App legt sie
	/// über jede Serverantwort, damit ein Abhaken auf dem Sperrbildschirm
	/// nicht vom eigenen Nachladen überschrieben wird.
	public static func pendingActions(groupID: String) -> PendingWidgetActions {
		pendingStore(groupID: groupID)?.load() ?? PendingWidgetActions()
	}

	private static func containerURL(groupID: String) -> URL? {
		FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
	}

	/// Abgemeldet? Dann schreibt `publish` nichts mehr – sonst könnte ein noch
	/// laufendes Nachladen den Stand des abgemeldeten Kontos zurückschreiben.
	private static func isSignedOut(groupID: String) -> Bool {
		UserDefaults(suiteName: groupID)?.bool(forKey: signedOutKey) ?? false
	}

	/// Timeline-Snapshot nach einem `loadHome`/`toggleTask` der App spiegeln.
	/// Timelines werden nur neu geladen, wenn sich der Inhalt geändert hat
	/// (WidgetKit begrenzt die Reloads pro Tag).
	public static func publish(groupID: String, accent: WidgetSnapshot.Accent,
	                           home: MainEventsResponse) {
		guard !isSignedOut(groupID: groupID), let store = store(groupID: groupID) else { return }
		let changed = store.update { snapshot in
			snapshot.accent = accent
			snapshot.apply(home: home)
		}
		if changed { WidgetCenter.shared.reloadAllTimelines() }
	}

	/// Workflow-Snapshot nach einer erfolgreichen Workflow-Änderung spiegeln.
	public static func publish(groupID: String, accent: WidgetSnapshot.Accent,
	                           workflows: [Workflow]) {
		guard !isSignedOut(groupID: groupID) else { return }
		// Live Activities laufen unabhängig vom Snapshot-Container – auch ohne
		// App Group synchronisieren.
		Task { await WorkflowActivityController.sync(workflows: workflows) }
		guard let store = store(groupID: groupID) else { return }
		let changed = store.update { snapshot in
			snapshot.accent = accent
			snapshot.apply(workflows: workflows)
		}
		if changed { WidgetCenter.shared.reloadAllTimelines() }
	}

	// MARK: – Signal an die laufende App

	/// Darwin-Benachrichtigung „Widget-Aktion abgeschlossen" – erreicht die
	/// App auch prozessübergreifend (Widget-Extension → App).
	public static let actionNotification = "de.hott.horizont.widget-action"

	/// Laufende App(s) informieren: Daten neu laden.
	public static func postActionDone() {
		notify_post(actionNotification)
	}

	/// Auf abgeschlossene Widget-Aktionen hören (Main-Queue). Der Beobachter
	/// lebt, solange das zurückgegebene Objekt gehalten wird.
	public static func observeActions(_ handler: @escaping @MainActor () -> Void) -> WidgetActionObserver {
		WidgetActionObserver(name: actionNotification, handler: handler)
	}

	// MARK: – Zugangsdaten für die Widget-Extension

	/// Server-URL in die App-Group-Defaults, Zugangsdaten in die Keychain
	/// (mit accessGroup) – Vorbedingung für App Intents im Widget.
	public static func saveCredentials(groupID: String, serverURL: URL,
	                                   username: String, password: String) {
		let defaults = UserDefaults(suiteName: groupID)
		defaults?.set(serverURL.absoluteString, forKey: serverURLKey)
		defaults?.removeObject(forKey: signedOutKey)
		Keychain.set(usernameAccount, value: username, accessGroup: groupID)
		Keychain.set(passwordAccount, value: password, accessGroup: groupID)
	}

	/// Abmelden: geteilte Zugangsdaten, URL und Snapshot löschen, Widgets und
	/// Live Activities beenden.
	public static func signOut(groupID: String) {
		Keychain.delete(usernameAccount, accessGroup: groupID)
		Keychain.delete(passwordAccount, accessGroup: groupID)
		let defaults = UserDefaults(suiteName: groupID)
		defaults?.removeObject(forKey: serverURLKey)
		defaults?.set(true, forKey: signedOutKey)
		store(groupID: groupID)?.clear()
		pendingStore(groupID: groupID)?.clear()
		Task { await WorkflowActivityController.endAll() }
		WidgetCenter.shared.reloadAllTimelines()
	}

	/// Zugangsdaten für API-Aufrufe aus dem Widget-Kontext.
	///
	/// Zuerst die geteilten Daten (App Group + geteilte Keychain-Konten); fehlt
	/// einer oder beide Teile, Rückfall auf die eigenen App-Daten – der Intent
	/// kann nämlich auch im App-Prozess laufen, wo `UserDefaults.standard` und
	/// die App-Keychain dieselben Werte tragen wie im AuthStore.
	private static func credentials(groupID: String) -> (serverURL: URL, username: String, password: String)? {
		if let raw = UserDefaults(suiteName: groupID)?.string(forKey: serverURLKey),
		   let serverURL = URL(string: raw),
		   let username = Keychain.get(usernameAccount, accessGroup: groupID),
		   let password = Keychain.get(passwordAccount, accessGroup: groupID) {
			return (serverURL, username, password)
		}
		guard let raw = UserDefaults.standard.string(forKey: "serverURL"),
		      let serverURL = normalizeServerURL(raw),
		      let username = Keychain.get("username"),
		      let password = Keychain.get("password") else { return nil }
		return (serverURL, username, password)
	}

	/// Wie AuthStore.normalize: http(s) ergänzen, Slash am Ende abschneiden.
	private static func normalizeServerURL(_ raw: String) -> URL? {
		var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if s.isEmpty { return nil }
		if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
		while s.hasSuffix("/") { s.removeLast() }
		return URL(string: s)
	}

	// MARK: – Aktionen aus Widget-Intents

	/// Aufgabe aus dem Widget abhaken (mit Still-Login bei abgelaufener Session).
	///
	/// Ablauf: als ausstehend eintragen und Widget sofort optimistisch
	/// aktualisieren → Server → austragen und laufende App benachrichtigen.
	/// Fehler: Markierung zurücknehmen, Hinweis anzeigen.
	public static func completeTask(groupID: String, calendarId: String, uid: String) async {
		let store = store(groupID: groupID)
		let pending = pendingStore(groupID: groupID)
		let action = PendingWidgetAction.task(calendarId: calendarId, uid: uid)
		guard let creds = credentials(groupID: groupID) else {
			fail(store)
			return
		}
		pending?.add(action)
		store?.update { snapshot in
			snapshot.markTaskCompleted(calendarId: calendarId, uid: uid)
			snapshot.notice = nil
		}
		WidgetCenter.shared.reloadAllTimelines()

		let api = APIClient(serverURL: creds.serverURL)
		do {
			try await withRelogin(api, creds) {
				try await api.updateTaskCompleted(calendarId: calendarId, uid: uid, completed: true)
			}
			pending?.remove(action)
			// Ohne laufende App plant sonst niemand die Mitteilungen neu.
			await LocalReminders.removeFromPending(
				key: EventItem.reminderKey(calendarId: calendarId, uid: uid))
			// Zwischenzeitliches Nachladen der App kann den Snapshot
			// überschrieben haben – Markierung sicherheitshalber erneut setzen.
			store?.update { $0.markTaskCompleted(calendarId: calendarId, uid: uid) }
			WidgetCenter.shared.reloadAllTimelines()
		} catch {
			pending?.remove(action)
			store?.update { $0.markTaskOpen(calendarId: calendarId, uid: uid) }
			fail(store)
		}
		postActionDone()
	}

	/// Workflow-Schritt aus dem Widget bzw. der Live-Aktivität erledigen.
	///
	/// Live-Aktivität und Widget rücken sofort optimistisch weiter; die
	/// Server-Antwort ersetzt den Zustand, ein Fehler setzt ihn zurück.
	public static func completeStep(groupID: String, workflowId: String, stepId: String) async {
		let store = store(groupID: groupID)
		let pending = pendingStore(groupID: groupID)
		let action = PendingWidgetAction.step(workflowId: workflowId, stepId: stepId)
		guard let creds = credentials(groupID: groupID) else {
			await WorkflowActivityController.fail(workflowId: workflowId, message: failureNotice)
			fail(store)
			return
		}
		pending?.add(action)
		let previousActivity = await WorkflowActivityController.beginCompleting(
			workflowId: workflowId, stepId: stepId)
		let previousFlow = store?.load()?.workflows.first { $0.id == workflowId }
		store?.update { snapshot in
			snapshot.markStepDone(workflowId: workflowId, stepId: stepId)
			snapshot.notice = nil
		}
		WidgetCenter.shared.reloadAllTimelines()

		let api = APIClient(serverURL: creds.serverURL)
		do {
			let updated = try await withRelogin(api, creds) {
				try await api.updateStep(workflowId: workflowId, stepId: stepId, done: true)
			}
			pending?.remove(action)
			store?.update { snapshot in
				snapshot.apply(workflow: updated)
				snapshot.notice = nil
			}
			await WorkflowActivityController.sync(workflow: updated)
			WidgetCenter.shared.reloadAllTimelines()
		} catch {
			pending?.remove(action)
			store?.update { $0.restore(flow: previousFlow) }
			await WorkflowActivityController.fail(workflowId: workflowId, message: failureNotice,
			                                      restoring: previousActivity)
			fail(store)
		}
		postActionDone()
	}

	/// API-Aufruf – bei 401 einmal mit den geteilten Zugangsdaten neu einloggen.
	private static func withRelogin<T>(_ api: APIClient,
	                                   _ creds: (serverURL: URL, username: String, password: String),
	                                   _ call: () async throws -> T) async throws -> T {
		do {
			return try await call()
		} catch {
			guard case APIError.unauthorized = error else { throw error }
			_ = try await api.login(username: creds.username, password: creds.password)
			return try await call()
		}
	}

	/// Fehlerhinweis schreiben und Timelines neu laden (geschieht immer).
	private static func fail(_ store: WidgetStore?) {
		store?.update { $0.notice = failureNotice }
		WidgetCenter.shared.reloadAllTimelines()
	}
}

/// Hält eine Darwin-Benachrichtigungs-Registrierung (`notify_register_dispatch`)
/// und hebt sie beim Freigeben auf.
public final class WidgetActionObserver {
	private var token: Int32 = NOTIFY_TOKEN_INVALID

	init(name: String, handler: @escaping @MainActor () -> Void) {
		notify_register_dispatch(name, &token, DispatchQueue.main) { _ in
			MainActor.assumeIsolated { handler() }
		}
	}

	deinit {
		if token != NOTIFY_TOKEN_INVALID { notify_cancel(token) }
	}
}
#endif
