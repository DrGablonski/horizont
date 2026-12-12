import Foundation
import BackgroundTasks
import HorizontKit

/// Periodisches Hintergrund-Update („Background App Refresh").
///
/// iOS entscheidet selbst, wann ein Lauf startet – regelmäßig, auch nachts,
/// aber nicht im Stromsparmodus. Jeder Lauf lädt die Startseite und schreibt
/// den Widget-Snapshot, damit Home-Screen- und Sperrbildschirm-Widgets aktuell
/// bleiben, ohne die App dazu zu bewegen, offen zu bleiben.
///
/// Der Lauf wird bewusst NICHT über den AuthStore gestartet: dessen Initializer
/// startet sofort einen eigenen Login-Lauf und wäre im Hintergrund ungewollt.
enum BackgroundRefresh {
	/// Muss zu `BGTaskSchedulerPermittedIdentifiers` in project.yml passen.
	static let taskId = "de.hott.horizont.iphone.refresh"

	/// Nächsten Lauf einplanen (frühestens in 30 Minuten).
	///
	/// iOS erlaubt pro App nur eine begrenzte Zahl eingebuchter Aufgaben und
	/// lehnt zusätzliche stillschweigend ab – ein Fehler ist also harmlos und
	/// wird bewusst ignoriert.
	static func schedule() {
		// Abgemeldet (keine Zugangsdaten) → iOS nicht unnötig wecken lassen.
		guard Keychain.get("username") != nil else { return }
		let request = BGAppRefreshTaskRequest(identifier: taskId)
		request.earliestBeginDate = Date().addingTimeInterval(30 * 60)
		try? BGTaskScheduler.shared.submit(request)
	}

	/// Ein Lauf: nächsten Lauf einbuchen, Daten laden, Widgets versorgen.
	@MainActor
	static func run() async {
		// Nächsten Lauf zuerst einbuchen, damit die Kette nicht reißt, wenn das
		// Laden später abbricht.
		schedule()

		guard Keychain.get("username") != nil, let raw = UserDefaults.standard.string(forKey: "serverURL"),
		      let url = AuthStore.normalize(raw) else { return }

		let api = APIClient(serverURL: url)

		// 1.) Session-Cookie darf noch gültig sein (Server kennt die Session).
		if (try? await api.me()) == nil {
			// 2.) Nach Server-Neustart gibt es nur den Still-Login.
			guard let username = Keychain.get("username"),
			      let password = Keychain.get("password") else { return }
			guard (try? await api.login(username: username, password: password)) != nil else { return }
		}

		// 3.) Startseite laden; fehlschlägt der Abruf, bleibt der alte Snapshot.
		if let home = try? await api.mainEvents(), home.error == nil,
		   UserDefaults.standard.string(forKey: "serverURL") == raw,
		   Keychain.get("username") != nil, !Task.isCancelled {
			let preset = ThemeStore.shared.accentPreset
			WidgetBridge.publish(groupID: AppGroup.id, accent: .init(light: preset.light, dark: preset.dark), home: home)
			await TerminReminders.shared.sync(home)
		}
	}
}
