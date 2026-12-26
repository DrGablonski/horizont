import HorizontKit
import SwiftUI
import AppKit

/// Die Menüleiste teilt den Datenstand mit allen Fenstern dieser Anmeldung.
struct MenuBarRootView: View {
	@Environment(AuthStore.self) private var auth

	/// ID des angepinnten Workflows (gleicher Schlüssel wie im Editor).
	@AppStorage(WorkflowEditorView.focusMenuKey) private var focusWorkflowId: String = ""

	@Environment(\.openWindow) private var openWindow
	private var store: AppStore? { auth.store }

	private let panelWidth: CGFloat = 340

	var body: some View {
		content
			.frame(width: panelWidth)
			.padding(DS.Space.md)
			.background(DS.background)
			.task(id: auth.client?.sessionID) {
				await store?.prefetchIfNeeded()
			}
	}

	// MARK: – Zustandspaare (auth.status)

	@ViewBuilder
	private var content: some View {
		switch auth.status {
		case .checking:
			VStack(spacing: DS.Space.md) {
				ProgressView()
				Text("Anmeldung wird geprüft …")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
			.frame(maxWidth: .infinity)
			.padding(.vertical, DS.Space.xl)
		case .guest:
			guestPane
		case .authenticated:
			homePane
		}
	}

	/// Nicht angemeldet: Hinweis + Sprung ins Hauptfenster (Login).
	private var guestPane: some View {
		VStack(spacing: DS.Space.sm) {
			Text("Bitte anmelden")
				.font(DS.Typo.cardTitle)
			Button {
				openMainWindow()
			} label: {
				Label("Horizont öffnen", systemImage: "macwindow")
					.frame(maxWidth: .infinity, alignment: .leading)
			}
			.ghostButton()
			.padding(.top, DS.Space.xs)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, DS.Space.md)
	}

	// MARK: – Inhalt (authenticated)

	private var homePane: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			focusSection

			HStack(spacing: DS.Space.xs) {
				Text("Horizont")
					.font(DS.Typo.cardTitle)
				Spacer()
				if store?.homeBusy == true {
					ProgressView()
						.controlSize(.small)
				}
				Button {
					Task { await store?.refresh() }
				} label: {
					Image(systemName: "arrow.clockwise")
						.font(.system(size: 11, weight: .semibold))
				}
				.ghostButton()
				.disabled(store?.homeBusy == true)
			}

			if let store {
				if store.home == nil && store.homeError == nil {
					// Erster Ladevorgang: Skelett-Blöcke.
					VStack(spacing: DS.Space.sm) {
						ForEach(0..<3, id: \.self) { _ in
							SkeletonBlock(height: 13)
						}
					}
					.padding(.vertical, DS.Space.sm)
					.redacted(reason: .placeholder)
				} else {
					listSection(store)
				}
			} else {
				ProgressView()
					.frame(maxWidth: .infinity)
					.padding(.vertical, DS.Space.md)
			}

			if let item = store?.lastCompleted {
				HStack {
					Text("„\(item.summary)“ erledigt").lineLimit(1)
					Spacer()
					Button("Rückgängig") { store?.undo() }
				}
			}
			if let err = store?.actionError ?? store?.homeError ?? store?.workflowsError {
				Text(err)
					.font(DS.Typo.meta)
					.foregroundStyle(DS.danger)
					.lineLimit(2)
			}

			Divider()

			Button {
				openMainWindow()
			} label: {
				Label("Horizont öffnen", systemImage: "macwindow")
					.frame(maxWidth: .infinity, alignment: .leading)
			}
			.ghostButton()
		}
	}

	// MARK: – Fokus (angepinnter Workflow)

	/// Workflow, der für die Menüleiste gemerkt ist – nur solange er offen
	/// ist. Fertig (`completedAt`) oder gelöscht → nil, der Abschnitt
	/// verschwindet dann.
	private func focusWorkflow(in store: AppStore) -> Workflow? {
		guard !focusWorkflowId.isEmpty,
		      let wf = store.workflow(focusWorkflowId),
		      wf.completedAt == nil,
		      wf.steps.contains(where: { !$0.done }) else { return nil }
		return wf
	}

	/// Aktueller Schritt: `activeStepId`, sonst der erste offene.
	private func currentStep(of wf: Workflow) -> WorkflowStep? {
		if let id = wf.activeStepId,
		   let step = wf.steps.first(where: { $0.id == id && !$0.done }) {
			return step
		}
		return wf.steps.first(where: { !$0.done })
	}

	/// Oben im Panel: Titel, Fortschritt und aktueller Schritt des
	/// angepinnten Workflows – der Haken-Knopf hakt ihn direkt ab.
	@ViewBuilder
	private var focusSection: some View {
		if let store,
		   let wf = focusWorkflow(in: store),
		   let step = currentStep(of: wf) {
			// Position des aktuellen Schritts, wie in der Live-Aktivität.
			let position = (wf.steps.firstIndex { $0.id == step.id } ?? 0) + 1
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				HStack(spacing: DS.Space.xs) {
					Text(wf.title)
						.font(DS.Typo.cardTitle)
						.foregroundStyle(DS.textPrimary)
						.lineLimit(1)
					Spacer()
					Text("\(position) von \(wf.steps.count)")
						.font(DS.Typo.meta.monospacedDigit())
						.foregroundStyle(DS.textSecondary)
				}

				HStack(spacing: DS.Space.sm) {
					Button {
						Task { await store.toggleStep(workflowId: wf.id, stepId: step.id) }
					} label: {
						Image(systemName: "circle")
							.font(.system(size: 14))
							.foregroundStyle(DS.accent)
							.menuBarMark()
					}
					.buttonStyle(.plain)
					.accessibilityLabel("Schritt abhaken: \(step.title)")

					Text(step.title)
						.font(.callout)
						.foregroundStyle(DS.textPrimary)
						.lineLimit(2)
					Spacer(minLength: DS.Space.xs)
				}
			}
			Divider()
		}
	}

	private func listSection(_ store: AppStore) -> some View {
		let all = store.home?.panels.flatMap(\.days) ?? []
		let tasks = all.flatMap(\.events).filter { $0.kind == "task" && $0.completed != true }
		let today = store.home?.todayKey
		let events = all.filter { $0.dayKey == today }.flatMap(\.events).filter { $0.kind != "task" }
		let due = tasks.filter { $0.overdue != true && $0.startMs != 0 }
		let todayTasks = due.filter { task in all.contains { $0.dayKey == today && $0.events.contains { $0.id == task.id } } }
		let later = due.filter { task in !todayTasks.contains { $0.id == task.id } }
		return Group {
			if tasks.isEmpty && events.isEmpty {
				if store.homeError == nil {
					Text(store.home?.configured == false ? "Kein Kalender verbunden." : "Heute steht nichts an.")
						.foregroundStyle(DS.textSecondary)
				}
			} else {
				ScrollView {
					VStack(alignment: .leading, spacing: DS.Space.xs) {
						if !events.isEmpty {
							heading("Termine heute")
							ForEach(events) { event in
								Button { MainWindowMarker.present(using: openWindow, destination: event.id) } label: {
									MenuBarEventRow(event: event)
								}.buttonStyle(.plain)
							}
						}
						taskGroup("Überfällig", tasks.filter { $0.overdue == true }, store)
						taskGroup("Heute fällig", todayTasks, store, showsDate: false)
						taskGroup("Später", later, store)
						taskGroup("Ohne Datum", tasks.filter { $0.startMs == 0 && $0.dueKey == nil }, store)
					}
					.padding(.horizontal, DS.Space.sm)
				}
				.frame(maxHeight: 360)
				// Luft für Fokusrahmen und Laufbalken, die Flucht bleibt gleich.
				.padding(.horizontal, -DS.Space.sm)
			}
		}
	}

	private func heading(_ title: String) -> some View {
		Text(title).font(DS.Typo.metaStrong).foregroundStyle(DS.textSecondary)
			.padding(.top, DS.Space.sm).accessibilityAddTraits(.isHeader)
	}

	@ViewBuilder private func taskGroup(_ title: String, _ tasks: [EventItem], _ store: AppStore,
	                                    showsDate: Bool = true) -> some View {
		if !tasks.isEmpty {
			heading(title)
			ForEach(tasks) { task in
				MenuBarTaskRow(event: task, writable: task.itemWriteRestriction(in: store.calendars) == nil,
				               showsDate: showsDate,
				               onSelect: { MainWindowMarker.present(using: openWindow, destination: task.id) }) {
					await store.toggleTask(task)
				}
			}
		}
	}

	private func openMainWindow() {
		MainWindowMarker.present(using: openWindow)
	}
}

// MARK: – Zeilen

private extension View {
	/// Gemeinsame Spalte für Punkte und Kreise, damit alle Titel fluchten.
	func menuBarMark() -> some View { frame(width: 18) }
}

/// Kompakte Task-Zeile mit Kreis-Schalter zum Abhaken.
private struct MenuBarTaskRow: View {
	let event: EventItem
	let writable: Bool
	let showsDate: Bool
	let onSelect: () -> Void
	let onToggle: () async -> Void

	@State private var toggling = false

	private var isOverdue: Bool { event.overdue == true }

	/// Überfällig „seit Di“ wie auf der Startseite, sonst das Datum.
	private var dateText: String? {
		guard showsDate, let date = event.taskDueDate else { return nil }
		return isOverdue ? "seit \(EventRowView.shortDay(date))" : date.formatted(.dateTime.day().month())
	}

	var body: some View {
		HStack(spacing: DS.Space.sm) {
			Button {
				guard !toggling else { return }
				toggling = true
				Task {
					await onToggle()
					toggling = false
				}
			} label: {
				Image(systemName: (event.completed ?? false) ? "checkmark.circle.fill" : "circle")
					.font(.system(size: 14, weight: .regular))
					.foregroundStyle(DS.textSecondary)
					.scaleEffect(toggling ? 0.8 : 1)
					.menuBarMark()
			}
			.buttonStyle(.plain)
			.disabled(toggling || !writable)
			.accessibilityLabel(writable ? "Abhaken: \(event.summary)" : "Schreibgeschützt")

			Button(event.summary, action: onSelect)
				.buttonStyle(.plain)
				.font(.callout)
				.strikethrough(event.completed ?? false)
				.foregroundStyle((event.completed ?? false) ? DS.textSecondary : DS.textPrimary)
				.lineLimit(1)

			Spacer(minLength: DS.Space.xs)
			if let dateText {
				Text(dateText)
					.font(DS.Typo.meta).foregroundStyle(isOverdue ? DS.danger : DS.textSecondary)
			}
		}
		.padding(.vertical, DS.Space.xs)
	}
}

/// Kompakte Termin-Zeile (nur farbiges Pünktchen + Uhrzeit, nicht abhakbar).
private struct MenuBarEventRow: View {
	let event: EventItem

	var body: some View {
		HStack(spacing: DS.Space.sm) {
			Circle()
				.fill(Color(hex: event.calendarColor))
				.frame(width: 8, height: 8)
				.menuBarMark()

			Text(event.summary)
				.font(.callout)
				.foregroundStyle(DS.textPrimary)
				.lineLimit(1)

			Spacer(minLength: DS.Space.xs)

			if !event.allDay {
				Text(Fmt.time(event.startMs))
					.font(DS.Typo.meta.monospacedDigit())
					.foregroundStyle(DS.textSecondary)
			}
		}
		.padding(.vertical, DS.Space.xs)
	}
}
