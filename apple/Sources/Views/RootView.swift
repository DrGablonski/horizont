import AppKit
import HorizontKit
import SwiftUI

struct RootView: View {
	@Environment(AuthStore.self) private var auth
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		Group {
			switch auth.status {
			case .checking:
				ProgressView("Wird verbunden …")
			case .guest:
				LoginView()
			case .authenticated:
				if let store = auth.store {
					MacMainView().environment(store).id(ObjectIdentifier(store))
				}
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(DS.background)
		.background(MainWindowMarker())
		.onAppear {
			let open = openWindow
			Notifier.shared.openEntry = { eventID in
				MainWindowMarker.present(using: open, destination: eventID ?? "")
			}
		}
	}
}

/// Die Menüleiste und Systemmeldungen dürfen kein Einstellungsfenster aktivieren.
struct MainWindowMarker: NSViewRepresentable {
	@MainActor static let windows = NSHashTable<NSWindow>.weakObjects()
	@MainActor static var pending: String?
	static let destination = Notification.Name("hz.openEntry")

	final class Marker: NSView {
		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			if let window {
				MainWindowMarker.windows.add(window)
				window.isRestorable = false
				window.titlebarAppearsTransparent = true
			}
		}
	}

	func makeNSView(context: Context) -> NSView { Marker() }
	func updateNSView(_ nsView: NSView, context: Context) {}

	@MainActor static func present(using open: OpenWindowAction, destination: String? = nil) {
		NSApp.activate(ignoringOtherApps: true)
		pending = destination
		if let window = NSApp.orderedWindows.first(where: { windows.contains($0) }) {
			window.deminiaturize(nil)
			window.makeKeyAndOrderFront(nil)
			NotificationCenter.default.post(name: self.destination, object: nil)
		} else {
			open(id: "main")
		}
	}
}

private extension View {
	/// macOS 26 zeichnet unter der Titelleiste einen Scrollrand. Unter der
	/// eigenen Leiste erschiene er als zweiter, versetzter Streifen.
	@ViewBuilder func plainScrollTop() -> some View {
		if #available(macOS 26.0, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
	}
}

struct MacMainView: View {
	@Environment(AppStore.self) private var store
	@Environment(\.controlActiveState) private var active
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@State private var nav = MacNavigation()
	@State private var showsSearch = false
	@FocusState private var searching: Bool

	init(navigation: MacNavigation? = nil) {
		_nav = State(initialValue: navigation ?? MacNavigation())
	}

	// In drei Schritten, als ein Ausdruck ist er älteren Compilern zu groß.
	var body: some View {
		@Bindable var nav = nav
		observedWindow
			.sheet(item: $nav.sheet, onDismiss: openPendingEntry) { sheet in
				sheetView(sheet).environment(nav)
			}
			.confirmationDialog("Eintrag dauerhaft löschen?", isPresented: Binding(
				get: { nav.deleteCandidate != nil && nav.sheet == nil },
				set: { if !$0 { nav.deleteCandidate = nil } }
			), titleVisibility: .visible, presenting: nav.deleteCandidate) { item in
				Button("Löschen", role: .destructive) {
					nav.cancelEditing()
					Task { await store.deleteItem(item) }
				}
				Button("Abbrechen", role: .cancel) {}
			} message: { item in
				Text("„\(item.summary)“ wird aus „\(item.calendarName)“ entfernt.")
			}
	}

	private var window: some View {
		content.frame(maxWidth: .infinity, maxHeight: .infinity).plainScrollTop()
			.overlay(alignment: .top) { failure }
			.overlay(alignment: .bottom) { feedback }
			.toolbar { bar }
			.toolbarBackground(.hidden, for: .windowToolbar)
			.background {
				HorizonSilhouette(travel: nav.landscape).ignoresSafeArea()
			}
			.environment(nav)
	}

	private var observedWindow: some View {
		window
			.focusedSceneValue(\.navigation, nav.sheet == nil ? nav : nil)
			.task { await store.prefetchIfNeeded() }
			.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
				Task { await store.refresh() }
			}
			.onChange(of: nav.reloadID) {
				if nav.section != .calendar && !nav.isSearching { Task { await store.refresh() } }
			}
			// Bereich, Zeitraum, Kalendertag oder Suche verlassen: Entwurf speichern.
			.onChange(of: nav.place) {
				if let editor = nav.editor, editor.place != nav.place { leaveEditor() }
			}
			.onDisappear { leaveEditor() }
			.onChange(of: nav.searchRequest) { openSearch() }
			.onChange(of: searching) { if !searching && !nav.isSearching { showsSearch = false } }
			.onChange(of: store.calendars) {
				nav.hiddenCalendars.formIntersection(store.calendars.filter { !$0.hidden }.map(\.id))
			}
			.onChange(of: active, initial: true) { openPendingEntry() }
			.onReceive(NotificationCenter.default.publisher(for: MainWindowMarker.destination)) { _ in openPendingEntry() }
	}

	@ViewBuilder private var content: some View {
		if nav.isSearching {
			CalendarSearchView()
		} else if nav.section == .calendar {
			ArchiveView()
		} else if nav.section == .horizon {
			HomeView()
		} else {
			WorkflowsView()
		}
	}

	/// Echte Toolbar statt eigener Leiste: Eigene Knöpfe unter der Titelleiste
	/// bekämen keine Klicks. Ampel, Reiter und Aktionen teilen sich so eine Zeile.
	@ToolbarContentBuilder private var bar: some ToolbarContent {
		if #available(macOS 26.0, *) {
			ToolbarItem(placement: .principal) { tabs }.sharedBackgroundVisibility(.hidden)
			ToolbarItem(placement: .primaryAction) { actions }.sharedBackgroundVisibility(.hidden)
		} else {
			ToolbarItem(placement: .principal) { tabs }
			ToolbarItem(placement: .primaryAction) { actions }
		}
	}

	private var tabs: some View {
		HStack(spacing: DS.Space.xs) {
			ForEach(MacNavigation.Section.allCases) { section in
				let selected = section == nav.section && !nav.isSearching
				Button {
					closeSearch()
					nav.select(section)
				} label: {
					Text(section.rawValue)
						.font(.system(size: 14, weight: selected ? .semibold : .regular))
						.foregroundStyle(selected ? DS.textPrimary : DS.textSecondary)
						.padding(.horizontal, DS.Space.md).frame(height: 30)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.accessibilityAddTraits(selected ? .isSelected : [])
				.accessibilityIdentifier("nav.\(section.rawValue)")
			}
		}
	}

	private var actions: some View {
		HStack(spacing: DS.Space.xs) {
			if nav.section != .workflows || nav.isSearching { filterMenu }
			if showsSearch || nav.isSearching {
				searchField
			} else {
				Button("Suchen", systemImage: "magnifyingglass", action: openSearch)
					.labelStyle(.iconOnly).ghostButton().help("Suchen (⌘F)")
			}
			SettingsLink { Label("Einstellungen", systemImage: "gearshape").labelStyle(.iconOnly) }
				.ghostButton().help("Einstellungen (⌘,)")
		}
		.foregroundStyle(DS.textSecondary)
	}

	private var searchField: some View {
		@Bindable var nav = nav
		return HStack(spacing: 6) {
			Image(systemName: "magnifyingglass").foregroundStyle(DS.textSecondary)
			TextField("Suchen", text: $nav.query, prompt: dsPrompt("Suchen"))
				.textFieldStyle(.plain)
				.foregroundStyle(DS.textPrimary)
				.focused($searching)
				.accessibilityIdentifier("global.search")
				.onExitCommand(perform: closeSearch)
			Button("Suche schließen", systemImage: "xmark.circle.fill", action: closeSearch)
				.labelStyle(.iconOnly).buttonStyle(.plain)
		}
		.padding(.horizontal, 10).frame(width: 200, height: 29)
		.background(DS.fillSubtle, in: RoundedRectangle(cornerRadius: 14.5, style: .circular))
		.overlay(RoundedRectangle(cornerRadius: 14.5, style: .circular).strokeBorder(searching ? DS.accent : DS.border))
	}

	/// Das Feld muss erst im Fenster stehen, bevor es den Fokus annimmt.
	private func openSearch() {
		showsSearch = true
		Task { searching = true }
	}

	private func closeSearch() {
		nav.query = ""
		searching = false
		showsSearch = false
	}

	private var filterMenu: some View {
		let available = store.calendars.filter { !$0.hidden }
		let count = nav.hiddenCalendars.count
		return Menu {
			Text("Nur in diesem Fenster")
			ForEach(available) { cal in
				Toggle([cal.name, cal.connectionName].compactMap { $0 }.joined(separator: " · "), isOn: Binding(
					get: { nav.isIncluded(cal.id) },
					set: { included in
						if included { nav.hiddenCalendars.remove(cal.id) }
						else { nav.hiddenCalendars.insert(cal.id) }
					}))
			}
			Divider()
			Button("Alle anzeigen") { nav.hiddenCalendars.removeAll() }.disabled(count == 0)
		} label: {
			HStack(spacing: 4) {
				Image(systemName: "line.3.horizontal.decrease")
				if count > 0 { Text("\(available.count - count)/\(available.count)") }
			}
			.foregroundStyle(count > 0 ? DS.accent : DS.textSecondary)
		}
		.disabled(available.count < 2 && count == 0)
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
		.help("Kalender in diesem Fenster filtern")
		.accessibilityLabel("Kalender filtern")
	}

	@ViewBuilder private func sheetView(_ sheet: MacNavigation.Sheet) -> some View {
		switch sheet {
		case .create(let event, let date, let title, let exactTime):
			QuickAddTaskView(initialEvent: event, date: date, title: title, exactTime: exactTime) { day in
				nav.saved = .init(day: day)
			}
		case .workflow:
			WorkflowEditorView()
				.onChange(of: store.createdWorkflowID) {
					if let id = store.createdWorkflowID { nav.selectWorkflow(id) }
				}
		}
	}

	private func leaveEditor() {
		Task { await nav.leaveEditor(store) }
	}

	private func openPendingEntry() {
		guard active == .key, nav.sheet == nil, let id = MainWindowMarker.pending else { return }
		MainWindowMarker.pending = nil
		nav.select(.horizon)
		guard !id.isEmpty else { return }
		Task {
			if store.home == nil { await store.loadHome() }
			for panel in store.home?.panels ?? [] {
				for day in panel.days {
					// Erledigte Aufgaben zeigt die Startseite nicht.
					guard let item = day.events.first(where: { $0.id == id }),
					      item.kind != "task" || item.completed != true else { continue }
					nav.hiddenCalendars.remove(item.calendarId)
					if let period = MacNavigation.Period.allCases.first(where: { $0.panelID == panel.id }) {
						nav.period = period
					}
					await nav.open(item, slot: MacNavigation.slot(day.dayKey, item), store: store)
					return
				}
			}
			store.actionError = "Dieser Eintrag ist im aktuellen Zeitraum nicht mehr verfügbar."
		}
	}

	/// Die Meldung schwebt oberhalb der Eingabezeile.
	private var feedbackInset: CGFloat { nav.isSearching ? DS.Space.lg : 88 }

	private func messageTransition(from edge: Edge) -> AnyTransition {
		reduceMotion ? .opacity : .opacity.combined(with: .move(edge: edge))
	}

	private var failure: some View {
		ZStack {
			if let error = store.actionError {
				FloatingMessage(text: error, icon: "exclamationmark.triangle.fill", tint: DS.danger,
				                close: { store.actionError = nil })
					.transition(messageTransition(from: .top))
			}
		}
		.animation(.easeOut(duration: 0.2), value: store.actionError)
		.padding(.top, DS.Space.sm)
		.padding(.horizontal, DS.Space.xl)
	}

	private var feedback: some View {
		ZStack {
			if let item = store.lastCompleted {
				FloatingMessage(text: "„\(item.summary)“ erledigt", close: { store.dismissUndo() }) {
					Button("Rückgängig") { store.undo() }
						.accessibilityIdentifier("task.undo")
				}
				.transition(messageTransition(from: .bottom))
			} else if let saved = nav.saved {
				FloatingMessage(
					text: saved.day.map { "Gespeichert für \($0.formatted(date: .abbreviated, time: .omitted))" }
						?? "Gespeichert",
					close: { nav.saved = nil }
				) {
					// Aufgaben ohne Datum stehen nicht im Kalender.
					if let day = saved.day {
						Button("Im Kalender zeigen") { showInCalendar(day) }
					}
				}
				.transition(messageTransition(from: .bottom))
				.task(id: saved.id) {
					do { try await Task.sleep(for: .seconds(12)) } catch { return }
					nav.saved = nil
				}
			}
		}
		.lineLimit(1)
		.animation(.easeOut(duration: 0.2), value: store.lastCompleted?.id)
		.animation(.easeOut(duration: 0.2), value: nav.saved?.id)
		.padding(.bottom, feedbackInset)
		.padding(.horizontal, DS.Space.xl)
	}

	private func showInCalendar(_ day: Date) {
		nav.show(day)
		nav.select(.calendar)
		nav.saved = nil
		if !nav.hiddenCalendars.isEmpty {
			nav.hiddenCalendars.removeAll()
			store.actionError = "Zum Anzeigen wurden die Kalenderfilter in diesem Fenster zurückgesetzt."
		}
	}
}

/// Kompakte Meldung, die über dem Inhalt schwebt und nichts verschiebt.
private struct FloatingMessage<Actions: View>: View {
	let text: String
	var icon = "checkmark.circle.fill"
	var tint = DS.success
	let close: () -> Void
	@ViewBuilder var actions: Actions

	var body: some View {
		HStack(spacing: DS.Space.md) {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
				Text(text).foregroundStyle(DS.textPrimary)
			}
			actions
				.fontWeight(.semibold)
				.foregroundStyle(DS.accent)
				.fixedSize()
			Button(action: close) {
				Image(systemName: "xmark")
					.font(.caption.weight(.semibold))
					.foregroundStyle(DS.textSecondary)
					.frame(width: 24, height: 24)
					.contentShape(Rectangle())
			}
			.help("Meldung schließen")
			.accessibilityLabel("Meldung schließen")
		}
		.font(.callout)
		.buttonStyle(.plain)
		.padding(.leading, DS.Space.lg)
		.padding(.trailing, DS.Space.sm)
		.padding(.vertical, DS.Space.sm)
		.background(DS.cardElevated, in: shape)
		.overlay(shape.strokeBorder(DS.border))
		.shadow(color: .black.opacity(0.18), radius: 12, y: 4)
		.frame(maxWidth: 560)
	}

	private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .circular) }
}

extension FloatingMessage where Actions == EmptyView {
	init(text: String, icon: String, tint: Color, close: @escaping () -> Void) {
		self.init(text: text, icon: icon, tint: tint, close: close) { EmptyView() }
	}
}
