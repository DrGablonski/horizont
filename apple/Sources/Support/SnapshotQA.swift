#if DEBUG
import HorizontKit
import SwiftUI
import AppKit

/// QA-Helfer (nur Debug): rendert die Bereiche offscreen als PNGs, damit die UI
/// ohne Bildschirm prüfbar ist.
enum SnapshotQA {
	/// Haupt-Einstieg: lädt Daten und schreibt PNGs in dir.
	@MainActor
	static func shootAll(dir: String, url: URL, auth: AuthStore) async {
		fputs("[shot] shootAll start\n", stderr)
		let client = auth.client ?? APIClient(serverURL: url)
		let nav = MacNavigation()
		let store = AppStore(client: client)
		// Daten laden
		await store.loadHome()
		fputs("[shot] home loaded=\(store.home != nil) err=\(store.homeError ?? "-")\n", stderr)

		await store.loadWorkflows()
		await store.loadCalendars()
		await store.loadCategories()
		await store.loadConnections()
		await store.loadNotify()
		fputs("[shot] wfs=\(store.workflows.count)\n", stderr)

		func render<V: View>(_ name: String, _ view: V, width: CGFloat, height: CGFloat, dark: Bool = false, pause: TimeInterval = 1.2, hasOwnBackground: Bool = false) async {
			fputs("[shot] rendering \(name)\n", stderr)
			// Echtes Fenster + cacheDisplay: rendert auch NSViewRepresentables
			// (ImageRenderer kann die nicht und zeigt Platzhalter).
			let host = NSHostingView(rootView: AnyView(
				ZStack {
					// Views außerhalb der Shell haben keinen eigenen Hintergrund –
					// nur MacMainView (shell) bringt AmbientBackground selbst mit.
					if !hasOwnBackground { DS.background }
					view.environment(nav).environment(store).environment(auth).environment(ThemeStore.shared)
				}
				.frame(width: width, height: height)))
			let win = NSWindow(
				contentRect: NSRect(x: -4000, y: -4000, width: width, height: height),
				styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
			win.isReleasedWhenClosed = false
			win.title = name
			if dark { win.appearance = NSAppearance(named: .darkAqua) }
			win.contentView = host
			// Nicht im Weg: hinter allen Fenstern und ohne Mausklicks.
			win.ignoresMouseEvents = true
			win.orderBack(nil)
			// Wartet, ohne den Hauptthread zu belegen. Sonst blieben alle
			// .task-Ladevorgänge stehen und die Bilder zeigten nur Ladezustände.
			try? await Task.sleep(for: .seconds(pause))
			let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
			if let rep {
				host.cacheDisplay(in: host.bounds, to: rep)
				if let png = rep.representation(using: .png, properties: [:]) {
					try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
					fputs("[shot] wrote \(name).png\n", stderr)
				} else {
					fputs("[shot] FAILED \(name)\n", stderr)
				}
			} else {
				fputs("[shot] no rep \(name)\n", stderr)
			}
			win.close()
		}

		// `-HZShotGroup fenster|einstellungen|dialoge`: nur diesen Teil, sonst alles.
		let group = UserDefaults.standard.string(forKey: "HZShotGroup")
		func wants(_ name: String) -> Bool { group == nil || group == name }
		let designBefore = ThemeStore.shared.design
		defer { ThemeStore.shared.design = designBefore }
		if wants("fenster") {
		await shootMainWindow(dir: dir)
		await render("login", LoginView(), width: 520, height: 640, pause: 0.6, hasOwnBackground: true)
		await render("login-dark", LoginView(), width: 520, height: 640, dark: true, pause: 0.6, hasOwnBackground: true)
		for design in [AppDesign.dark, .light] {
			ThemeStore.shared.design = design
			for section in MacNavigation.Section.allCases {
				let navigation = MacNavigation()
				navigation.select(section)
				let name = "\(design.rawValue)-\(section.rawValue.lowercased())"
				await render(name, MacMainView(navigation: navigation), width: 1100, height: 720, pause: 0.6, hasOwnBackground: true)
				if design == .dark {
					await render(name + "-klein", MacMainView(navigation: navigation), width: 860, height: 560, pause: 0.6, hasOwnBackground: true)
				}
			}
		}
		}
		if wants("einstellungen") {
		let areaBefore = UserDefaults.standard.string(forKey: SettingsView.areaKey)
		ThemeStore.shared.design = .dark
		for a in SettingsView.Area.allCases {
			UserDefaults.standard.set(a.rawValue, forKey: SettingsView.areaKey)
			await render("settings-\(a.id.lowercased())", SettingsView(), width: 900, height: 900, pause: 0.8)
		}
		UserDefaults.standard.set(SettingsView.Area.appearance.rawValue, forKey: SettingsView.areaKey)
		ThemeStore.shared.design = .light
		await render("settings-light", SettingsView(), width: 900, height: 900, pause: 0.8)
		// Ausgangszustand wiederherstellen (QA soll Einstellungen nicht verbiegen).
		ThemeStore.shared.design = designBefore
		if let areaBefore {
			UserDefaults.standard.set(areaBefore, forKey: SettingsView.areaKey)
		} else {
			UserDefaults.standard.removeObject(forKey: SettingsView.areaKey)
		}
		}
		guard wants("dialoge") else { return }
		await render("quickadd", QuickAddTaskView(), width: 460, height: 560, pause: 0.8)
		await render("quickadd-dark", QuickAddTaskView(), width: 460, height: 560, dark: true, pause: 0.8)
		await render("quickadd-event", QuickAddTaskView(initialEvent: true), width: 460, height: 560, pause: 0.8)

		// Workflow-Dialoge (anlegen + bearbeiten an synthetischem Workflow).
		await render("workflow-create", WorkflowEditorView(), width: 460, height: 560, pause: 0.8)
		if let wfSample = try? JSONDecoder().decode(Workflow.self, from: Data("""
		{"id":"w1","title":"Projektabschluss – Woche 12","notes":"Notizen testen","createdAt":1762560000000,
		 "updatedAt":1762560000000,"completedAt":null,"activeStepId":"s1",
		 "steps":[{"id":"s1","title":"Kundenpräsentation finalisieren","done":false,"completedAt":null},
		          {"id":"s2","title":"Protokoll versenden","done":true,"completedAt":1762563600000}],
		 "progress":0.5}
		""".utf8)) {
			await render("workflow-edit", WorkflowEditorView(workflow: wfSample), width: 460, height: 560, pause: 0.8)
		}


		// Bearbeiten-Dialog an einem synthetischen Task demonstrieren.
		if let sample = try? JSONDecoder().decode(EventItem.self, from: Data("""
		{"id":"s1","uid":"s1","calendarId":"c1","calendarName":"Privat","calendarColor":"#E15759",
		 "summary":"Router-Firmware prüfen","startMs":1762560000000,"endMs":1762563600000,
		 "allDay":false,"kind":"task","completed":false,"dueKey":"2026-11-09","category":"Technik",
		 "categoryColor":"#59A14F","overdue":false}
		""".utf8)) {
			await render("edit", EditItemView(event: sample), width: 460, height: 620, pause: 0.8)
			await render("edit-dark", EditItemView(event: sample), width: 460, height: 620, dark: true, pause: 0.8)
		}
	}

	/// Das echte Hauptfenster samt Ampel. Ein nachgestellter Klick auf „Kalender“
	/// prüft, dass die Knöpfe in der Titelleiste Klicks auch wirklich bekommen.
	@MainActor
	private static func shootMainWindow(dir: String) async {
		guard let win = MainWindowMarker.windows.allObjects.first,
		      let frame = win.contentView?.superview else {
			fputs("[shot] FAILED fenster\n", stderr)
			return
		}
		func shoot(_ name: String) {
			guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
			frame.cacheDisplay(in: frame.bounds, to: rep)
			try? rep.representation(using: .png, properties: [:])?
				.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
		}
		try? await Task.sleep(for: .seconds(1))
		shoot("fenster")
		func click(x: CGFloat, fromTop y: CGFloat, _ name: String) async {
			let point = NSPoint(x: x, y: frame.bounds.height - y)
			fputs("[shot] Klickziel \(name): \(frame.hitTest(point).map { String(describing: type(of: $0)) } ?? "-") key=\(win.isKeyWindow)\n", stderr)
			for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
				if let event = NSEvent.mouseEvent(
					with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
					windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
					NSApp.postEvent(event, atStart: false)
				}
			}
			try? await Task.sleep(for: .seconds(0.8))
			shoot(name)
		}
		let middle = frame.bounds.midX
		await click(x: 100, fromTop: frame.bounds.height - 30, "klick-zukunft")
		await click(x: 100, fromTop: 82, "klick-zurueck")
		await click(x: 100, fromTop: 82, "klick-vergangenheit")
		// Eingabezeile: Text eintippen und mit Return anlegen.
		func field(in view: NSView) -> NSTextField? {
			if let field = view as? NSTextField, field.isEditable { return field }
			return view.subviews.lazy.compactMap { field(in: $0) }.first
		}
		if let content = win.contentView, let composer = field(in: content), win.makeFirstResponder(composer) {
			composer.currentEditor()?.insertText("Kerzen besorgen")
			try? await Task.sleep(for: .seconds(0.4))
			shoot("eingabe-text")
			composer.currentEditor()?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
			try? await Task.sleep(for: .seconds(1))
			shoot("eingabe-angelegt")
		} else {
			fputs("[shot] FAILED eingabe\n", stderr)
		}
		await click(x: middle, fromTop: 26, "klick-kalender")
		await click(x: middle + 90, fromTop: 26, "klick-workflows")
	}
}
#endif
