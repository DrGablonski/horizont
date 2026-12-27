import SwiftUI

/// Speichert offene Einträge, bevor sich die App beendet.
final class AppDelegate: NSObject, NSApplicationDelegate {
	private var discards = false

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		guard !discards, MacNavigation.hasUnsavedEntries else { return .terminateNow }
		// Nicht `.terminateLater`: Kommt das Beenden selbst aus einem Task (Updater),
		// liefe das Speichern erst nach dessen Ende und die App hinge.
		Task {
			if await !MacNavigation.saveOpenEntries() {
				let alert = NSAlert()
				alert.messageText = "Die Änderung konnte nicht gespeichert werden."
				alert.informativeText = "Beim Beenden geht die Änderung am geöffneten Eintrag verloren."
				alert.addButton(withTitle: "Abbrechen")
				alert.addButton(withTitle: "Trotzdem beenden")
				guard alert.runModal() == .alertSecondButtonReturn else { return }
				discards = true
			}
			sender.terminate(nil)
		}
		return .terminateCancel
	}
}

@main
struct HorizontApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@State private var auth = AuthStore()
	@State private var theme = ThemeStore.shared
	@State private var updater = MacUpdater.shared
	#if DEBUG
	/// QA: `…/Horizont.app/Contents/MacOS/Horizont -HZShot <dir>` rendert PNGs
	/// und beendet sich danach (nutzt gespeicherte Login-Daten).
	@State private var shotDir: String?
	/// QA: `…/Horizont.app/Contents/MacOS/Horizont -HZNotifyTest` löst eine
	/// echte Systemmeldung aus (Prüfen von Berechtigung + Versand).
	@State private var notifySelfTest = false
	#endif

	init() {
		// UI-Tests: frischer Zustand vor dem ersten Login-Versuch (nur Debug).
		UITestSupport.prepareLaunch()
		// Systemmeldungen: Delegate + Kategorie vor dem ersten Fenster.
		Notifier.shared.install()
		#if DEBUG
		let args = CommandLine.arguments
		if let i = args.firstIndex(of: "-HZShot"), i + 1 < args.count {
			_shotDir = State(initialValue: args[i + 1])
		}
		if args.contains("-HZNotifyTest") {
			_notifySelfTest = State(initialValue: true)
		}
		#endif
	}

	var body: some Scene {
		WindowGroup("Horizont", id: "main") {
			RootView()
				.environment(auth)
				.environment(theme)
				.environment(updater)
				.frame(minWidth: 860, minHeight: 560)
				.task { theme.apply() }
				// Update-Prüfung: sofort fällig (wenn alt) und alle 6 Stunden.
				.task { if !AppLaunch.isQARun && !AppLaunch.usesMock { updater.checkIfDue() } }
				.task {
					while !Task.isCancelled && !AppLaunch.isQARun && !AppLaunch.usesMock {
						do { try await Task.sleep(for: .seconds(21600)) } catch { return } // 6 Stunden
						updater.checkIfDue()
					}
				}
				.sheet(isPresented: Binding(
					get: { updater.showPrompt },
					set: { updater.showPrompt = $0 }
				)) {
					UpdatePromptView().environment(updater)
				}
				// QA-Hilfen existieren nur in Debug-Builds (siehe unten).
				#if DEBUG
				.task(id: auth.status) { await runShotsIfNeeded() }
				.task(id: auth.status) { await runNotifySelfTestIfNeeded() }
				#endif
		}
		.windowToolbarStyle(.unified(showsTitle: false))
		.defaultSize(width: 1100, height: 720)
		.commands {
			MacCommands()
			// Updates: manuelle Prüfung neben „Über Horizont“.
			CommandGroup(after: .appInfo) {
				Button("Nach Updates suchen …") {
					Task { await MacUpdater.shared.check(userInitiated: true) }
				}
			}
		}

		Settings {
			Group {
				if let store = auth.store {
					SettingsView().environment(store).id(ObjectIdentifier(store))
				} else {
					EmptyStateView(title: "Bitte zuerst anmelden", systemImage: "person.crop.circle")
				}
			}
			.frame(minWidth: 820, idealWidth: 940, minHeight: 520, idealHeight: 680)
			.background(DS.background)
			.environment(auth)
			.environment(theme)
			.environment(updater)
		}

		// Menuleiste: Schnellzugriff (offene Tasks + Termine heute).
		// Läuft immer; der innere View prüft auth.status (Gast → "Bitte anmelden").
		// .window-Style ist macOS 13+.
		MenuBarExtra("Horizont", systemImage: "circle.dotted") {
			MenuBarRootView()
				.environment(auth)
				.environment(theme)
		}
		.menuBarExtraStyle(.window)
	}

	#if DEBUG
	private func runShotsIfNeeded() async {
		guard let dir = shotDir, auth.status != .checking else { return }
		guard auth.status == .authenticated,
		      let url = AuthStore.normalize(auth.serverURL) else {
			fputs("[shot] not authenticated – Abbruch\n", stderr)
			// Login-Screens trotzdem zeigen.
			await SnapshotQA.shootAll(dir: dir, url: URL(string: "http://127.0.0.1:1")!, auth: auth)
			NSApp.terminate(nil)
			return
		}
		await SnapshotQA.shootAll(dir: dir, url: url, auth: auth)
		NSApp.terminate(nil)
	}

	/// QA: echte Systemmeldung versenden und das Ergebnis in die Konsole schreiben.
	/// Läuft nur mit `-HZNotifyTest`; die App bleibt danach geöffnet.
	@MainActor
	private func runNotifySelfTestIfNeeded() async {
		guard notifySelfTest, auth.status != .checking else { return }
		await Notifier.shared.requestPermission()
		// Auf das Berechtigungsgespräch kann der Nutzer ewig brauchen → nachziehen.
		var waited = 0
		while Notifier.shared.status == .notDetermined && waited < 120 {
			try? await Task.sleep(for: .seconds(1))
			waited += 1
			await Notifier.shared.refresh()
		}
		let err = Notifier.shared.send(
			identifier: "qa:\(Int(Date().timeIntervalSince1970))",
			title: "Horizont · Selbsttest",
			body: "Wenn du das liest, funktionieren Systemmeldungen.",
			sound: true)
		fputs("[notify] status=\(String(describing: Notifier.shared.status)) "
		      + "canSend=\(Notifier.shared.canSend) err=\(err ?? "ok")\n", stderr)
	}
	#endif
}
