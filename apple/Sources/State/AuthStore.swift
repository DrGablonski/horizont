import HorizontKit
import Foundation
import AppKit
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
	private(set) var store: AppStore?
	/// Für die stille Neuanmeldung, falls der Schlüsselbund nicht lesbar ist.
	@ObservationIgnored private var password: String?

	var serverURL: String {
		get { UserDefaults.standard.string(forKey: "serverURL") ?? "" }
		set { UserDefaults.standard.set(newValue, forKey: "serverURL") }
	}

	var lastUsername: String {
		AppLaunch.usesMock ? "" : Keychain.get("username") ?? ""
	}

	init() {
		Task { await restore() }
	}

	private func restore() async {
		guard let url = Self.normalize(serverURL) else { status = .guest; return }
		guard !AppLaunch.usesMock, let username = Keychain.get("username"),
		      let password = Keychain.get("password"),
		      Keychain.get("loginServer").map({ $0 == url.absoluteString }) ?? true else {
			// Auch Server mit vorgelagerter Anmeldung können /me direkt beantworten.
			let api = APIClient(serverURL: url, account: "")
			guard let me = try? await api.me() else { status = .guest; return }
			activate(api, user: me)
			return
		}
		do {
			try await connect(url, username, password, restoring: true)
		} catch APIError.unauthorized {
			SnapshotStore.remove(SnapshotStore.key(url, username))
			clearSession()
		} catch {
			status = .guest
			WidgetBridge.signOut(groupID: AppGroup.id)
		}
	}

	func login(server: String, username: String, password: String) async throws {
		guard let url = Self.normalize(server) else {
			throw APIError.server("Bitte gültige Server-URL angeben.")
		}
		try await connect(url, username, password, restoring: false)
	}

	private func connect(_ url: URL, _ username: String, _ password: String, restoring: Bool) async throws {
		let api = APIClient(serverURL: url, account: username)
		if AppLaunch.usesMock {
			let me = try await api.login(username: username, password: password)
			activate(api, user: me)
			return
		}
		let key = SnapshotStore.key(url, username)
		let cached = SnapshotStore.load(AppUser.self, name: "user", serverBase: key)
		let current: AppUser
		do {
			current = try await api.login(username: username, password: password)
			if cached?.id != current.id {
				SnapshotStore.remove(key)
				WidgetBridge.signOut(groupID: AppGroup.id)
			}
			SnapshotStore.remove(url.absoluteString)
			SnapshotStore.save(current, name: "user", serverBase: key)
		} catch APIError.network(let message) {
			guard restoring, let cached else { throw APIError.network(message) }
			current = cached
		}
		await api.onUnauthorized { [weak self, weak api] in
			guard let self, let api else { throw APIError.unauthorized() }
			try await self.reauthenticate(api, expectedID: current.id)
		}
		serverURL = url.absoluteString
		self.password = password
		Keychain.set("loginServer", value: url.absoluteString)
		if !restoring {
			Keychain.set("username", value: username)
			Keychain.set("password", value: password)
		}
		activate(api, user: current)
		WidgetBridge.saveCredentials(groupID: AppGroup.id, serverURL: url,
		                             username: username, password: password)
	}

	private func activate(_ api: APIClient, user: AppUser) {
		client = api
		self.user = user
		if !AppLaunch.usesMock { SnapshotStore.activeSession = api.sessionID }
		let data = AppStore(client: api)
		store = data
		status = .authenticated
		if !AppLaunch.usesMock { ReminderEngine.shared.start(store: data) }
	}

	private func reauthenticate(_ api: APIClient, expectedID: String) async throws {
		guard client === api, let username = api.account else { throw APIError.unauthorized() }
		guard let password = password ?? Keychain.get("password") else {
			clearSession()
			throw APIError.unauthorized()
		}
		do {
			let refreshed = try await api.login(username: username, password: password)
			guard client === api, refreshed.id == expectedID else { throw APIError.unauthorized() }
			user = refreshed
		} catch APIError.unauthorized {
			if client === api { clearSession() }
			throw APIError.unauthorized()
		}
	}

	func logout() async {
		let previous = client
		clearSession()
		try? await previous?.logout()
	}

	private func clearSession() {
		ReminderEngine.shared.stop()
		store = nil
		NSApp.dockTile.badgeLabel = nil
		if AppLaunch.usesMock {
			client = nil
			user = nil
			status = .guest
			return
		}
		if let api = client, let account = api.account {
			SnapshotStore.remove(SnapshotStore.key(api.baseURL, account))
		}
		SnapshotStore.activeSession = nil
		password = nil
		Keychain.delete("loginServer")
		Keychain.delete("username")
		Keychain.delete("password")
		client = nil
		user = nil
		status = .guest
		WidgetBridge.signOut(groupID: AppGroup.id)
	}

	/// http(s) ergänzen, Slash am Ende ab.
	static func normalize(_ raw: String) -> URL? {
		var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if s.isEmpty { return nil }
		if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
		while s.hasSuffix("/") { s.removeLast() }
		guard let url = URL(string: s), let host = url.host, !host.isEmpty,
		      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
		return url
	}
}
