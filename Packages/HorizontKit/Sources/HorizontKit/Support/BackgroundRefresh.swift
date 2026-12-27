#if os(iOS)
import BackgroundTasks
import Foundation

/// Periodisches Hintergrund-Update („Background App Refresh“) von iPhone und iPad.
///
/// iOS entscheidet selbst, wann ein Lauf startet – oft mehrmals am Tag, aber
/// nicht im Stromsparmodus und selten für kaum genutzte Apps. Jeder Lauf lädt
/// die Startseite, schreibt den Widget-Snapshot und plant die Mitteilungen neu.
///
/// Der Lauf wird bewusst NICHT über den AuthStore der App gestartet: dessen
/// Initializer startet sofort einen eigenen Login-Lauf.
public enum BackgroundRefresh {
	/// Nächsten Lauf einplanen (frühestens in 30 Minuten). `taskID` muss zu
	/// `BGTaskSchedulerPermittedIdentifiers` der App passen.
	///
	/// iOS erlaubt pro App nur eine begrenzte Zahl eingebuchter Aufgaben und
	/// lehnt zusätzliche stillschweigend ab – ein Fehler ist also harmlos.
	public static func schedule(taskID: String) {
		// Abgemeldet (keine Zugangsdaten) → iOS nicht unnötig wecken lassen.
		guard Keychain.get("username") != nil else { return }
		let request = BGAppRefreshTaskRequest(identifier: taskID)
		request.earliestBeginDate = Date().addingTimeInterval(30 * 60)
		try? BGTaskScheduler.shared.submit(request)
	}

	/// Ein Lauf: nächsten Lauf einbuchen, Daten laden, Widgets und Mitteilungen
	/// versorgen. `serverURL` ist die bereinigte Adresse aus den Einstellungen.
	@MainActor
	public static func run(taskID: String, groupID: String, accent: WidgetSnapshot.Accent,
	                       serverURL: URL?) async {
		// Nächsten Lauf zuerst einbuchen, damit die Kette nicht reißt, wenn das
		// Laden später abbricht.
		schedule(taskID: taskID)

		let raw = UserDefaults.standard.string(forKey: "serverURL")
		guard Keychain.get("username") != nil, let url = serverURL else { return }
		let api = APIClient(serverURL: url)

		// 1.) Session-Cookie darf noch gültig sein (Server kennt die Session).
		if (try? await api.me()) == nil {
			// 2.) Nach Server-Neustart gibt es nur den Still-Login.
			guard let username = Keychain.get("username"),
			      let password = Keychain.get("password") else { return }
			guard (try? await api.login(username: username, password: password)) != nil else { return }
		}

		// 3.) Startseite laden; fehlschlägt der Abruf, bleibt der alte Stand.
		if var home = try? await api.mainEvents(), home.error == nil,
		   UserDefaults.standard.string(forKey: "serverURL") == raw,
		   Keychain.get("username") != nil, !Task.isCancelled {
			// Noch laufende Widget-Aktionen nicht wieder als offen melden.
			home = WidgetBridge.pendingActions(groupID: groupID).applying(to: home)
			WidgetBridge.publish(groupID: groupID, accent: accent, home: home)
			await LocalReminders.shared.sync(home)
		}
	}
}
#endif
