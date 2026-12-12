import AppKit
import Foundation
import HorizontKit
import Observation

/// Selbst-Update der macOS-App über GitHub-Releases (Tag `build-<N>`, siehe
/// `UpdateCheck`). Die App lädt die Mac-Zip, entpackt sie, prüft den
/// Herausgeber (`UpdatePublisher`), ersetzt sich selbst und startet neu – nach
/// Bestätigung durch den Nutzer. Ist der Herausgeber nicht prüfbar (z. B.
/// Ad-hoc-Signatur), bleibt nur der manuelle Download; Quarantäne-Attribute
/// werden nie entfernt.
///
/// Voraussetzung: Der App-Ordner muss schreibbar sein (z. B. /Applications).
/// Die App ist nicht gesandboxed, `Process` darf also laufen.
@MainActor
@Observable
final class MacUpdater {
	static let shared = MacUpdater()

	enum Phase: Equatable {
		case idle, checking, available(UpdateRelease), downloading, installing
		case failed(String), upToDate
		/// Automatische Installation nicht möglich → Release-Seite anbieten.
		case manual(UpdateRelease, String)
	}

	/// Aktueller Zustand der Update-Prüfung/Installation.
	var phase: Phase = .idle
	/// Steuert den Dialog im Hauptfenster.
	var showPrompt = false

	/// Ob automatisch (max. alle 6 Stunden) nach Updates gesucht wird.
	var autoCheck = (UserDefaults.standard.object(forKey: "update.autoCheck") as? Bool ?? true) {
		didSet { UserDefaults.standard.set(autoCheck, forKey: "update.autoCheck") }
	}

	/// Build-Nummer, die der Nutzer überspringen wollte.
	private var skippedBuild: Int {
		get { UserDefaults.standard.integer(forKey: "update.skippedBuild") }
		set { UserDefaults.standard.set(newValue, forKey: "update.skippedBuild") }
	}

	// MARK: – Prüfung

	/// Startet die Prüfung automatisch nur, wenn AutoCheck aktiv ist und die
	/// letzte Prüfung mehr als 6 Stunden zurückliegt.
	func checkIfDue() {
		guard autoCheck else { return }
		let last = UserDefaults.standard.double(forKey: "update.lastCheck")
		guard Date().timeIntervalSince1970 - last > 6 * 3600 else { return }
		Task { await check(userInitiated: false) }
	}

	/// Fragt GitHub nach dem neuesten Release. Offline oder Fehler: beim
	/// Nutzer klickt wird das gemeldet, beim stillen Lauf passiert nichts.
	func check(userInitiated: Bool) async {
		// Läuft gerade ein Update, nicht dazwischenfunken.
		if phase == .downloading || phase == .installing { return }
		phase = .checking
		UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "update.lastCheck")
		guard let release = await UpdateCheck.fetchNewest() else {
			if userInitiated { phase = .failed("Update-Server nicht erreichbar.") } else { phase = .idle }
			return
		}
		guard UpdateCheck.isNewer(release, than: UpdateCheck.currentBuild()) else {
			phase = userInitiated ? .upToDate : .idle
			return
		}
		phase = .available(release)
		// Eine übersprungene Version erscheint nur bei aktiver Suche erneut.
		if userInitiated || release.build != skippedBuild {
			showPrompt = true
		}
	}

	/// Merkt sich die Version, damit der Hinweis dafür nicht mehr erscheint.
	func skip(_ release: UpdateRelease) {
		skippedBuild = release.build
		showPrompt = false
	}

	// MARK: – Installation

	/// Ob die App sich selbst ersetzen kann: Der Bundle-Pfad muss auf ".app"
	/// enden und im übergeordneten Ordner schreibbar sein.
	var canInstall: Bool {
		let bundleURL = Bundle.main.bundleURL
		guard bundleURL.pathExtension == "app" else { return false }
		return FileManager.default.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path)
	}

	func install(_ release: UpdateRelease) async {
		if phase == .downloading || phase == .installing { return }
		guard let asset = UpdateCheck.asset(in: release, prefix: "Horizont-macOS-", suffix: ".zip") else {
			phase = .manual(release, "Im Release fehlt die macOS-Datei.")
			return
		}
		guard asset.size <= 300 * 1024 * 1024 else {
			phase = .manual(release, "Das Update ist größer als 300 MB.")
			return
		}
		phase = .downloading
		do {
			try await downloadAndInstall(release, asset: asset)
		} catch let error as InstallError {
			phase = .manual(release, error.message)
		} catch {
			phase = .manual(release, "Update fehlgeschlagen: \(error.localizedDescription)")
		}
	}

	private struct InstallError: Error {
		let message: String
	}

	private func downloadAndInstall(_ release: UpdateRelease, asset: UpdateAsset) async throws {
		let fm = FileManager.default

		let (tmpURL, response) = try await URLSession.shared.download(from: asset.url)
		defer { try? fm.removeItem(at: tmpURL) }
		guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
			throw InstallError(message: "Download fehlgeschlagen (unerwartete Server-Antwort).")
		}

		// Eigener, nur für diesen Benutzer lesbarer Arbeitsordner.
		let arbeit = fm.temporaryDirectory.appendingPathComponent("HorizontUpdate-\(UUID().uuidString)")
		try fm.createDirectory(at: arbeit, withIntermediateDirectories: false,
		                       attributes: [.posixPermissions: 0o700])
		defer { try? fm.removeItem(at: arbeit) }
		let zipZiel = arbeit.appendingPathComponent("update.zip")
		try fm.moveItem(at: tmpURL, to: zipZiel)

		// Entpacken: ditto erhält Signaturen und Attribute des App-Bundles.
		let ziel = arbeit.appendingPathComponent("entpackt")
		guard try await Self.ditto(["-x", "-k", zipZiel.path, ziel.path]) else {
			throw InstallError(message: "Entpacken fehlgeschlagen.")
		}
		let inhalte = try fm.contentsOfDirectory(at: ziel, includingPropertiesForKeys: [.isSymbolicLinkKey])
		let apps = inhalte.filter { $0.pathExtension == "app" }
		guard apps.count == 1,
		      try apps[0].resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
			throw InstallError(message: "Heruntergeladene App passt nicht.")
		}

		// Neben die laufende App kopieren (gleiches Volume) und genau diese Kopie
		// prüfen. Erst danach wird die alte App angefasst.
		let alt = Bundle.main.bundleURL
		let neu = alt.deletingLastPathComponent()
			.appendingPathComponent(".Horizont-Update-\(UUID().uuidString).app")
		var uebergeben = false
		defer { if !uebergeben { try? fm.removeItem(at: neu) } }
		guard try await Self.ditto([apps[0].path, neu.path]) else {
			throw InstallError(message: "Kopieren in den Programmordner fehlgeschlagen.")
		}
		let bundleID = Bundle.main.bundleIdentifier ?? ""
		let vertrauenswuerdig = await Task.detached {
			UpdatePublisher.isTrusted(appURL: neu, bundleID: bundleID)
		}.value
		guard vertrauenswuerdig else {
			throw InstallError(message: "Die Signatur des Updates konnte nicht bestätigt werden. "
				+ "Bitte von der Release-Seite laden und selbst installieren.")
		}
		// Die signierte Info.plist muss zum angekündigten, neueren Build passen.
		guard let bundle = Bundle(url: neu),
		      bundle.bundleIdentifier == bundleID,
		      UpdateCheck.currentBuild(bundle: bundle) == release.build,
		      UpdateCheck.isNewer(release, than: UpdateCheck.currentBuild()) else {
			throw InstallError(message: "Heruntergeladene App passt nicht.")
		}

		// Tausch nach App-Ende; Skript als Argument, damit keine Datei
		// ausgeführt wird, die sich austauschen ließe.
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/sh")
		process.arguments = ["-c", UpdateInstallScript.script, "sh",
		                     "\(ProcessInfo.processInfo.processIdentifier)", alt.path, neu.path]
		try process.run()
		uebergeben = true
		phase = .installing
		// Das Skript wartet auf dieses Ende; NICHT auf den Prozess warten.
		NSApplication.shared.terminate(nil)
	}

	/// `waitUntilExit` blockiert → in losgelöstem Task warten.
	private static func ditto(_ arguments: [String]) async throws -> Bool {
		try await Task.detached {
			let process = Process()
			process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
			process.arguments = arguments
			try process.run()
			process.waitUntilExit()
			return process.terminationStatus == 0
		}.value
	}
}
