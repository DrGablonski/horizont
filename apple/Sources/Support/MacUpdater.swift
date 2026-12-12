import AppKit
import Foundation
import HorizontKit
import Observation

/// Selbst-Update der macOS-App über GitHub-Releases (Tag `build-<N>`, siehe
/// `UpdateCheck`). Die App lädt die Mac-Zip, entpackt sie, prüft sie, ersetzt
/// sich selbst und startet neu – nach Bestätigung durch den Nutzer.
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
		guard let asset = UpdateCheck.asset(in: release, prefix: "Horizont-macOS-", suffix: ".zip") else {
			phase = .failed("Im Release fehlt die macOS-Datei.")
			return
		}
		guard asset.size <= 300 * 1024 * 1024 else {
			phase = .failed("Das Update ist größer als 300 MB.")
			return
		}
		phase = .downloading
		do {
			try await downloadAndInstall(release, asset: asset)
		} catch {
			phase = .failed("Update fehlgeschlagen: \(error.localizedDescription)")
		}
	}

	private func downloadAndInstall(_ release: UpdateRelease, asset: UpdateAsset) async throws {
		let fm = FileManager.default

		let (tmpURL, response) = try await URLSession.shared.download(from: asset.url)
		guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
			phase = .failed("Download fehlgeschlagen (Unerwartete Server-Antwort).")
			return
		}

		// Arbeitsordner frisch anlegen, damit keine alten Reste im Weg sind.
		let arbeit = fm.temporaryDirectory.appendingPathComponent("HorizontUpdate-\(release.build)")
		if fm.fileExists(atPath: arbeit.path) { try fm.removeItem(at: arbeit) }
		try fm.createDirectory(at: arbeit, withIntermediateDirectories: true)
		let zipZiel = arbeit.appendingPathComponent("update.zip")
		try fm.moveItem(at: tmpURL, to: zipZiel)

		// Entpacken: ditto erhält Signaturen und Attribute der App-Bundle.
		// waitUntilExit blockiert → in losgelöstem Task warten.
		let ziel = arbeit.appendingPathComponent("entpackt")
		let exitCode: Int32 = try await Task.detached {
			let process = Process()
			process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
			process.arguments = ["-x", "-k", zipZiel.path, ziel.path]
			try process.run()
			process.waitUntilExit()
			return process.terminationStatus
		}.value
		guard exitCode == 0 else {
			phase = .failed("Entpacken fehlgeschlagen.")
			return
		}

		// Die erste ".app" im Entpack-Ordner heraussuchen und prüfen, dass es
		// wirklich eine Horizont-Build mit der Release-Nummer ist.
		let inhalte = try fm.contentsOfDirectory(at: ziel, includingPropertiesForKeys: nil)
		guard let neueApp = inhalte.first(where: { $0.pathExtension == "app" }),
		      let bundle = Bundle(url: neueApp),
		      bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
		      UpdateCheck.currentBuild(bundle: bundle) == release.build else {
			phase = .failed("Heruntergeladene App passt nicht.")
			return
		}

		// Quarantäne-Flag entfernen, damit Gatekeeper die getauschte Kopie
		// nicht blockiert (Fehlschlag ist harmlos, z. B. ohne xattr).
		let xattr = Process()
		xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
		xattr.arguments = ["-dr", "com.apple.quarantine", neueApp.path]
		if (try? xattr.run()) != nil { xattr.waitUntilExit() }

		// Tausch-Skript: wartet auf das Ende dieser App, verschiebt die neue
		// an ihren Platz und startet sie neu.
		let skript = arbeit.appendingPathComponent("install.sh")
		try """
		#!/bin/sh
		# Wartet, bis die alte App beendet ist, tauscht sie aus und startet die neue.
		PID="$1"; OLD="$2"; NEW="$3"
		while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
		BAK="$OLD.alt-$$"
		mv "$OLD" "$BAK" || exit 1
		if mv "$NEW" "$OLD"; then rm -rf "$BAK"; else mv "$BAK" "$OLD"; fi
		open "$OLD"
		""".write(to: skript, atomically: true, encoding: .utf8)

		phase = .installing
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/sh")
		process.arguments = [skript.path, "\(ProcessInfo.processInfo.processIdentifier)",
		                     Bundle.main.bundleURL.path, neueApp.path]
		try process.run()
		// Das Skript wartet auf dieses Ende; NICHT auf den Prozess warten.
		NSApplication.shared.terminate(nil)
	}
}