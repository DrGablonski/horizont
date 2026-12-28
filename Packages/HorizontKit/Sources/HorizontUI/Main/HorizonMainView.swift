#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit

/// Gerüst von iPhone und iPad: oben im Himmel die Reiter samt Filter, Suche und
/// Einstellungen, darunter der Bereich. Keine Tab-Leiste, keine Seitenleiste.
public struct HorizonMainView: View {
	private let store: any HorizonStore
	private let screens: HorizonScreens

	@State private var nav = HorizonNavigation()
	@State private var editing: EntryEditing
	/// Ort, an dem die offene Kachel aufgeklappt wurde.
	@State private var editorPlace: HorizonNavigation.Place?
	@State private var barHeight = DS.touchTarget
	@State private var keyboard = false
	/// Flacher Bildschirm.
	@State private var short = false

	@Environment(\.horizontalSizeClass) private var horizontal
	@Environment(\.verticalSizeClass) private var vertical
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	public init(store: any HorizonStore, screens: HorizonScreens) {
		self.store = store
		self.screens = screens
		_editing = State(initialValue: EntryEditing(store: store))
	}

	/// Nur eine sichtbare Kachel: Sonst verschwände die Zeile beim Antippen.
	private var hidesComposer: Bool { keyboard && editing.editor?.shown == true }

	public var body: some View {
		window(titleTop: titleTop)
			// Ohne Tastatur gemessen, damit die Überschrift bleibt, wo sie war.
			.background {
				GeometryReader { geometry in
					Color.clear.onChange(of: geometry.size.height, initial: true) { _, height in
						short = height < 700
					}
				}
				.ignoresSafeArea(.keyboard)
			}
			.background(DS.background.ignoresSafeArea())
			.tint(DS.accent)
			.entryEditing(editing)
			.environment(nav)
			.preference(key: HorizonOccupiedKey.self, value: keyboard || editing.editor != nil)
			.background { shortcuts }
			.sheet(item: $nav.sheet, onDismiss: openPendingTarget) { sheetView($0) }
			.task { await store.prefetchIfNeeded() }
			.task { openPendingTarget() }
			.onReceive(NotificationCenter.default.publisher(for: LocalReminders.openTarget)) { _ in openPendingTarget() }
			.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
				Task { await store.refresh() }
			}
			.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
			.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
			// Rückkehr aus dem Hintergrund: Änderungen aus Widgets, Live-Aktivitäten
			// oder von anderen Geräten übernehmen.
			.onChange(of: scenePhase) { _, phase in
				guard phase == .active,
				      store.home != nil || !store.workflows.isEmpty else { return }
				nav.reloadID += 1
				Task {
					await store.loadWorkflows()
					await store.loadHome()
				}
			}
			// Bereich, Zeitraum, Kalendertag oder Suche verlassen: Entwurf speichern.
			// Die Reihenfolge zählt: Erst merken, wo die Kachel aufging.
			.onChange(of: editing.editor?.slot) { editorPlace = nav.place }
			.onChange(of: nav.place) { _, place in
				guard editing.editor != nil, editorPlace != place else { return }
				Task { await editing.leave() }
			}
			.onChange(of: store.createdWorkflowID) { _, id in
				if let id { nav.openWorkflow(id) }
			}
			// Einstellungen geschlossen: Kalender, Farben und Konten können sich geändert haben.
			.onChange(of: nav.sheet?.id) { old, new in
				if old == HorizonNavigation.Sheet.settings.id, new == nil { refresh() }
			}
			.onChange(of: store.calendars) { _, calendars in
				nav.hiddenCalendars.formIntersection(calendars.filter { !$0.hidden }.map(\.id))
			}
	}

	/// Unter den Reitern bleibt Himmel für die Berge.
	private var titleTop: CGFloat {
		if vertical == .compact { return barHeight + DS.Space.xs }
		// Umbrochene Reiter (große Schrift) brauchen den Platz selbst.
		if barHeight > 70 { return barHeight + DS.Space.xxl }
		if short { return barHeight + 44 }
		return barHeight + (horizontal == .regular ? 80 : 64)
	}

	private func window(titleTop: CGFloat) -> some View {
		content
			.environment(\.horizonTitleTop, titleTop)
			.environment(\.horizonHidesComposer, hidesComposer)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.background {
				HorizonSilhouette(travel: nav.landscape, titleTop: titleTop)
					.ignoresSafeArea(.keyboard)
			}
			.overlay(alignment: .top) {
				HorizonBar(store: store, nav: nav)
					.background {
						GeometryReader { proxy in
							Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in
								barHeight = height
							}
						}
					}
			}
			.overlay(alignment: .top) { failure.padding(.top, barHeight + DS.Space.xs) }
			.overlay(alignment: .bottom) { feedback }
	}

	/// Die Suche liegt über der Seite, statt sie zu ersetzen: Verschwindet die
	/// Seite, nimmt iOS dem Suchfeld beim ersten Zeichen die Tastatur weg.
	private var content: some View {
		ZStack {
			page
				.opacity(nav.isSearching ? 0 : 1)
				.allowsHitTesting(!nav.isSearching)
				.accessibilityHidden(nav.isSearching)
			// Steht schon bei leerem Feld bereit und bleibt, wenn es wieder leer wird.
			if nav.showsSearch || nav.isSearching {
				SearchPage(store: store)
					.opacity(nav.isSearching ? 1 : 0)
					.allowsHitTesting(nav.isSearching)
					.accessibilityHidden(!nav.isSearching)
			}
		}
	}

	/// Animiert wechselt die Seite nur beim Wischen, ein Reiter springt wie bisher.
	private var page: some View {
		ZStack {
			Group {
				switch nav.section {
				case .horizon: HomePage(store: store)
				case .calendar: CalendarPage(store: store)
				case .workflows: WorkflowsPage(store: store)
				}
			}
			.transition(slide)
		}
	}

	private var slide: AnyTransition {
		if reduceMotion { return .opacity }
		let forward = nav.slide > 0
		return .asymmetric(
			insertion: .move(edge: forward ? .trailing : .leading),
			removal: .move(edge: forward ? .leading : .trailing)
		).combined(with: .opacity)
	}

	// MARK: – Blätter

	@ViewBuilder private func sheetView(_ sheet: HorizonNavigation.Sheet) -> some View {
		switch sheet {
		case .newEntry(let request):
			NewEntrySheet(store: store, request: request) { nav.saved = .init(day: $0) }
		case .settings:
			screens.settings()
		case .workflow(let workflow):
			screens.workflowEditor(workflow)
		}
	}

	// MARK: – Aktionen

	private func refresh() {
		nav.reloadID += 1
		Task { await store.refresh() }
	}

	private func newEntry(event: Bool) {
		nav.sheet = .newEntry(.init(title: "", date: nav.targetDay, isEvent: event, hasTime: false))
	}

	/// Unsichtbare Knöpfe für Hardware-Tastaturen (iPad).
	private var shortcuts: some View {
		Group {
			ForEach(Array(HorizonNavigation.Section.allCases.enumerated()), id: \.element) { number, section in
				Button(section.rawValue) { nav.select(section) }
					.keyboardShortcut(KeyEquivalent(Character("\(number + 1)")))
			}
			Button("Suchen") { nav.showsSearch = true }.keyboardShortcut("f")
			Button("Aktualisieren", action: refresh).keyboardShortcut("r")
			Button("Neue Aufgabe") { newEntry(event: false) }.keyboardShortcut("n")
			Button("Neuer Termin") { newEntry(event: true) }.keyboardShortcut("n", modifiers: [.command, .shift])
			Button("Neuer Workflow") { nav.sheet = .workflow(nil) }.keyboardShortcut("n", modifiers: [.command, .control])
		}
		.opacity(0)
		.frame(width: 0, height: 0)
		.accessibilityHidden(true)
	}

	/// Aus einer Mitteilung: zum heutigen Tag oder zum Eintrag.
	private func openPendingTarget() {
		guard nav.sheet == nil, let target = LocalReminders.takePendingTarget() else { return }
		Task {
			await editing.leave()
			guard case .entry(let id) = target else { return nav.showToday() }
			nav.select(.horizon)
			if store.home == nil { await store.loadHome() }
			// Der erste Abruf beim Start kann diesen überholt haben.
			while store.home == nil && store.homeBusy { try? await Task.sleep(for: .milliseconds(100)) }
			for panel in store.home?.panels ?? [] {
				for day in panel.days {
					// Erledigte Aufgaben zeigt die Startseite nicht.
					guard let item = day.events.first(where: { $0.id == id }),
					      item.kind != "task" || item.completed != true else { continue }
					nav.hiddenCalendars.remove(item.calendarId)
					if let period = HorizonNavigation.Period.allCases.first(where: { $0.panelID == panel.id }) {
						nav.period = period
					}
					// Sonst gilt der eben vollzogene Wechsel als Verlassen der Kachel.
					editorPlace = nav.place
					// Ohne Animation: Direkt nach dem Start ginge die Änderung sonst
					// verloren, und die Kachel bliebe unsichtbar.
					await editing.open(item, slot: EntryEditing.slot(day.dayKey, item), animated: false)
					return
				}
			}
			store.actionError = "Dieser Eintrag ist im aktuellen Zeitraum nicht mehr verfügbar."
		}
	}

	private func showInCalendar(_ day: Date) {
		nav.select(.calendar)
		nav.show(day)
		nav.saved = nil
		if !nav.hiddenCalendars.isEmpty {
			nav.hiddenCalendars.removeAll()
			store.actionError = "Zum Anzeigen wurden die Kalenderfilter zurückgesetzt."
		}
	}

	// MARK: – Meldungen

	private func transition(from edge: Edge) -> AnyTransition {
		reduceMotion ? .opacity : .opacity.combined(with: .move(edge: edge))
	}

	private var failure: some View {
		ZStack {
			if let error = store.actionError {
				FloatingMessage(text: error, icon: "exclamationmark.triangle.fill", tint: DS.danger,
				                close: { store.actionError = nil }) { EmptyView() }
					.transition(transition(from: .top))
			}
		}
		.animation(.easeOut(duration: 0.2), value: store.actionError)
		.padding(.horizontal, DS.Space.lg)
		.onChange(of: store.actionError) { _, error in
			if let error { AccessibilityNotification.Announcement(error).post() }
		}
	}

	private var feedback: some View {
		ZStack {
			if let item = store.lastCompleted {
				FloatingMessage(text: "„\(item.summary)“ erledigt", close: { store.dismissUndo() }) {
					Button("Rückgängig") { store.undo() }
						.frame(minHeight: DS.touchTarget)
						.accessibilityIdentifier("task.undo")
				}
				.transition(transition(from: .bottom))
			} else if let saved = nav.saved {
				FloatingMessage(
					text: saved.day.map { "Gespeichert für \(Fmt.relativeDay($0))" } ?? "Gespeichert",
					close: { nav.saved = nil }
				) {
					// Aufgaben ohne Datum stehen nicht im Kalender.
					if let day = saved.day {
						Button("Anzeigen") { showInCalendar(day) }
							.frame(minHeight: DS.touchTarget)
							.accessibilityLabel("Im Kalender zeigen")
							.accessibilityIdentifier("saved.show")
					}
				}
				.transition(transition(from: .bottom))
				.task(id: saved.id) {
					do { try await Task.sleep(for: .seconds(12)) } catch { return }
					nav.saved = nil
				}
			}
		}
		.animation(.easeOut(duration: 0.2), value: store.lastCompleted?.id)
		.animation(.easeOut(duration: 0.2), value: nav.saved?.id)
		// Über der Eingabezeile.
		.padding(.bottom, nav.isSearching || hidesComposer ? DS.Space.lg : 84)
		.padding(.horizontal, DS.Space.lg)
		.onChange(of: store.lastCompleted?.id) {
			if let item = store.lastCompleted {
				AccessibilityNotification.Announcement("„\(item.summary)“ erledigt").post()
			}
		}
	}
}

/// Voller Editor für einen neuen Eintrag.
private struct NewEntrySheet: View {
	let store: any HorizonStore
	let request: EntryComposer.Request
	let onCreated: (Date?) -> Void

	var body: some View {
		NewEntryDialog(
			store: store, calendarsLoaded: store.calendarsLoaded, calendarsError: store.calendarsError,
			initialEvent: request.isEvent, date: request.date, title: request.title,
			// Die Eingabezeile legt Termine nur mit gewählter Uhrzeit an.
			exactTime: request.isEvent && request.hasTime, onCreated: onCreated)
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
		let shape = RoundedRectangle(cornerRadius: 22, style: .circular)
		HStack(spacing: DS.Space.md) {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
				Text(text)
					.foregroundStyle(DS.textPrimary)
					.lineLimit(3)
			}
			actions
				.fontWeight(.semibold)
				.foregroundStyle(DS.accent)
				.fixedSize()
			Button(action: close) {
				Image(systemName: "xmark")
					.font(.caption.weight(.semibold))
					.foregroundStyle(DS.textSecondary)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
					.contentShape(Rectangle())
			}
			.accessibilityLabel("Meldung schließen")
		}
		.font(.callout)
		.buttonStyle(.plain)
		.padding(.leading, DS.Space.lg)
		.frame(minHeight: DS.touchTarget)
		.background(DS.cardElevated, in: shape)
		.overlay(shape.strokeBorder(DS.border))
		.shadow(color: .black.opacity(0.18), radius: 12, y: 4)
		.frame(maxWidth: 560)
	}
}

/// `true`, solange eine Kachel offen oder die Tastatur sichtbar ist. Schwebende
/// Zusätze der Apps weichen dann.
public struct HorizonOccupiedKey: PreferenceKey {
	public static let defaultValue = false

	public static func reduce(value: inout Bool, nextValue: () -> Bool) {
		value = value || nextValue()
	}
}

private struct HidesComposerKey: EnvironmentKey {
	static let defaultValue = false
}

extension EnvironmentValues {
	/// Neben Tastatur und offener Kachel ist kein Platz für die Eingabezeile.
	var horizonHidesComposer: Bool {
		get { self[HidesComposerKey.self] }
		set { self[HidesComposerKey.self] = newValue }
	}
}

/// Eingabezeile von Startseite und Kalender.
struct HorizonComposer: View {
	let store: any HorizonStore
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.horizonHidesComposer) private var hidden
	@Environment(\.horizontalSizeClass) private var horizontal

	var body: some View {
		EntryComposer(
			store: store, targetDay: nav.targetDay, draft: nav.entryDraft,
			onCreated: { day in if !isVisible(day) { nav.saved = .init(day: day) } },
			onMore: { nav.sheet = .newEntry($0) })
			.dismissesKeyboardOnOutsideTap()
			.composerPlacement()
			.padding(.horizontal, DS.pageInset(horizontal))
			.swipesSections(enabled: !hidden)
			// Nur ausgeblendet, damit der angefangene Text bleibt.
			.frame(maxHeight: hidden ? 0 : nil)
			.opacity(hidden ? 0 : 1)
			.accessibilityHidden(hidden)
			.allowsHitTesting(!hidden)
	}

	/// Steht der neue Eintrag schon auf der gezeigten Seite?
	private func isVisible(_ day: Date?) -> Bool {
		if nav.section == .calendar { return day.map(nav.calendarShows) ?? false }
		// Aufgaben ohne Datum stehen unter „Jetzt“ bei heute.
		let today = Calendar.current.startOfDay(for: .now)
		let target = Calendar.current.startOfDay(for: day ?? today)
		guard nav.period == .now, let end = Calendar.current.date(byAdding: .day, value: 2, to: today) else { return false }
		return (today...end).contains(target)
	}
}
#endif
