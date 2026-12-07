import HorizontKit
import Foundation
import Observation

/// Login-Zustand der App.
/// Session-Cookie-Auth; Zugangsdaten liegen in der Keychain, damit die App
/// nach Server-Neustart (Sessions sind serverseitig In-Memory) still neu
/// einloggen kann.
@MainActor
@Observable
final class AuthStore {
	enum Status { case checking, guest, authenticated }

	private(set) var status: Status = .checking
	private(set) var user: AppUser?
	private(set) var client: APIClient?

	var serverURL: String {
		get { UserDefaults.standard.string(forKey: "serverURL") ?? "" }
		set { UserDefaults.standard.set(newValue, forKey: "serverURL") }
	}

	var lastUsername: String {
		Keychain.get("username") ?? ""
	}

	init() {
		Task { await restore() }
	}

	/// Versucht, die gespeicherte Session (Cookie) wiederzuverwenden,
	/// sonst Still-Login mit den Keychain-Zugangsdaten.
	func restore() async {
		guard !serverURL.isEmpty, let url = Self.normalize(serverURL) else {
			status = .guest
			return
		}
		let api = APIClient(serverURL: url)
		// 1.) Session-Cookie reicht, wenn der Server die Session noch kennt.
		if let me = try? await api.me() {
			self.client = api
			self.user = me
			self.status = .authenticated
			shareWidgetCredentials(url)
			ReminderEngine.shared.start(client: api)
			return
		}
		// 2.) Still-Login mit gespeicherten Zugangsdaten.
		guard let username = Keychain.get("username"),
		      let password = Keychain.get("password") else {
			status = .guest
			// Ohne Zugangsdaten kann die Widget-Extension nichts speichern –
			// alten Snapshot leeren und Widgets auf Leerzustand setzen.
			WidgetBridge.signOut(groupID: AppGroup.id)
			return
		}
		do {
			let u = try await api.login(username: username, password: password)
			self.client = api
			self.user = u
			self.status = .authenticated
			shareWidgetCredentials(url)
			ReminderEngine.shared.start(client: api)
		} catch {
			self.status = .guest
		}
	}

	func login(server: String, username: String, password: String) async throws {
		guard let url = Self.normalize(server) else {
			throw APIError.server("Bitte gültige Server-URL angeben (z. B. http://server.example:3001).")
		}
		let api = APIClient(serverURL: url)
		let u = try await api.login(username: username, password: password)
		self.serverURL = server.trimmingCharacters(in: .whitespacesAndNewlines)
		Keychain.set("username", value: username)
		Keychain.set("password", value: password)
		self.client = api
		self.user = u
		self.status = .authenticated
		WidgetBridge.saveCredentials(groupID: AppGroup.id, serverURL: url,
		                             username: username, password: password)
		ReminderEngine.shared.start(client: api)
	}

	func logout() async {
		ReminderEngine.shared.stop()
		try? await client?.logout()
		Keychain.delete("username")
		Keychain.delete("password")
		client = nil
		user = nil
		status = .guest
		WidgetBridge.signOut(groupID: AppGroup.id)
	}

	/// Server-URL + Keychain-Zugangsdaten mit der Widget-Extension teilen
	/// (nur wenn Zugangsdaten vorhanden – z. B. Still-Login- oder Cookie-Pfad).
	private func shareWidgetCredentials(_ url: URL) {
		guard let username = Keychain.get("username"),
		      let password = Keychain.get("password") else { return }
		WidgetBridge.saveCredentials(groupID: AppGroup.id, serverURL: url,
		                             username: username, password: password)
	}

	/// http(s) ergänzen, Slash am Ende ab.
	static func normalize(_ raw: String) -> URL? {
		var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if s.isEmpty { return nil }
		if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
		while s.hasSuffix("/") { s.removeLast() }
		return URL(string: s)
	}
}
