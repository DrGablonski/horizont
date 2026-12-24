import HorizontKit
import SwiftUI

/// Workflows als zweigliedrige Ansicht: links die Liste mit
/// Fortschrittstext, rechts der gewählte Workflow mit seinen Schritten.
/// Auswahl und „Neu“ laufen über die Fenster-Navigation (MacNavigation).
struct WorkflowsView: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav

	private var workflowIds: [String] { store.workflows.map(\.id) }

	var body: some View {
		Group {
			if store.workflowsBusy && store.workflows.isEmpty {
				TimelineSkeleton()
			} else if store.workflows.isEmpty {
				EmptyStateView(
					title: "Keine Workflows",
					systemImage: "checklist",
					description: store.workflowsError
						?? "Lege einen Workflow an, um Abläufe Schritt für Schritt abzuhaken.",
					actionTitle: "Neuer Workflow",
					action: { nav.newWorkflow() })
			} else {
				HStack(spacing: 0) {
					listColumn
					Divider().overlay(DS.border)
					detailColumn
				}
			}
		}
		.task {
			if store.workflows.isEmpty { await store.loadWorkflows() }
			ensureSelection()
		}
		.onChange(of: workflowIds) { _, _ in ensureSelection() }
	}

	// MARK: – Linke Spalte

	/// Schmale Spalte mit Titel und Fortschrittstext pro Workflow.
	private var listColumn: some View {
		ScrollView {
			VStack(spacing: DS.Space.xxs) {
				ForEach(store.workflows) { wf in
					WorkflowRow(
						workflow: wf,
						isSelected: wf.id == nav.workflowID,
						action: { nav.workflowID = wf.id })
				}
				Button {
					nav.newWorkflow()
				} label: {
					Label("Neuer Workflow", systemImage: "plus")
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding(DS.Space.sm)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.foregroundStyle(DS.textSecondary)
				.accessibilityIdentifier("workflow.new")
			}
			.padding(DS.Space.sm)
		}
		.frame(width: 264)
		.frame(maxHeight: .infinity)
		.background(DS.sidebar)
	}

	// MARK: – Rechte Spalte

	@ViewBuilder
	private var detailColumn: some View {
		if let id = nav.workflowID, store.workflow(id) != nil {
			// Eigene Identität je Workflow: Entwürfe wandern nicht mit.
			WorkflowDetailView(workflowId: id)
				.id(id)
		} else {
			EmptyStateView(
				title: "Workflow auswählen",
				systemImage: "checklist",
				description: "Wähle links einen Workflow aus, um seine Schritte zu sehen.")
		}
	}

	/// Sorgt dafür, dass immer ein vorhandener Workflow ausgewählt ist.
	/// Eine bereits gewählte Auswahl (z. B. aus der Suche) bleibt erhalten.
	private func ensureSelection() {
		guard !store.workflows.isEmpty else {
			nav.workflowID = nil
			return
		}
		if let id = nav.workflowID, store.workflow(id) != nil { return }
		nav.workflowID = store.workflows.first?.id
	}
}

// MARK: – Fortschritt

private extension Workflow {
	/// Alle vorhandenen Schritte sind erledigt.
	var allStepsDone: Bool { !steps.isEmpty && steps.allSatisfy(\.done) }

	var progressLabel: String {
		if steps.isEmpty { return "Noch keine Schritte" }
		if allStepsDone { return "Erledigt" }
		return "\(steps.filter(\.done).count) von \(steps.count) erledigt"
	}
}

/// Fortschritt als eine Textzeile (Liste und Detailkopf).
private struct WorkflowProgressText: View {
	let workflow: Workflow

	var body: some View {
		HStack(spacing: DS.Space.xs) {
			if workflow.allStepsDone {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(DS.success)
			}
			Text(workflow.progressLabel)
				.foregroundStyle(DS.textSecondary)
		}
		.font(DS.Typo.meta)
	}
}

// MARK: – Zeile in der Liste

/// Workflow-Zeile: Titel und Fortschrittstext.
private struct WorkflowRow: View {
	let workflow: Workflow
	let isSelected: Bool
	let action: () -> Void

	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			VStack(alignment: .leading, spacing: DS.Space.xxs) {
				Text(workflow.title)
					.font(.callout.weight(isSelected ? .semibold : .medium))
					.foregroundStyle(isSelected ? DS.textPrimary : DS.textSecondary)
					.lineLimit(2)
					.multilineTextAlignment(.leading)
				WorkflowProgressText(workflow: workflow)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, DS.Space.sm)
			.padding(.vertical, DS.Space.sm)
			.background(
				RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
					.fill(isSelected ? DS.tintSoft : hovering ? DS.rowHover : Color.clear)
			)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel("\(workflow.title), \(workflow.progressLabel)")
		.accessibilityIdentifier("workflow.\(workflow.id)")
		.accessibilityAddTraits(isSelected ? .isSelected : [])
		.onHover { hovering = $0 }
		.animation(.easeOut(duration: 0.12), value: hovering)
		.animation(.easeOut(duration: 0.12), value: isSelected)
	}
}

// MARK: – Detail (Fokus-Modus)

struct WorkflowDetailView: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	let workflowId: String

	/// Angehefteter Workflow der Menüleiste (siehe MenuBarRootView).
	@AppStorage(WorkflowEditorView.focusMenuKey) private var focusWorkflowId: String = ""

	// Bearbeiten/Löschen des Workflows selbst
	@State private var editing = false
	@State private var confirmDelete = false
	@State private var confirmReset = false

	// Schritt-Bearbeitung (inline umbenennen, löschen mit Rückfrage)
	@State private var editingStepId: String?
	@State private var stepDraft = ""
	@State private var renameBusy = false
	@FocusState private var renameFocused: Bool
	@State private var stepDeleteCandidate: WorkflowStep?
	@State private var newStepTitle = ""
	@State private var stepBusy = false
	@State private var actionError: String?

	var body: some View {
		Group {
			if let wf = store.workflow(workflowId) {
				VStack(spacing: 0) {
					detailHeader(wf)
					Divider().overlay(DS.border)
					detailBody(wf)
				}
				.sheet(isPresented: $editing) {
					WorkflowEditorView(workflow: wf)
				}
				.confirmationDialog(
					"Workflow löschen?",
					isPresented: $confirmDelete,
					titleVisibility: .visible
				) {
					Button("Löschen", role: .destructive) {
						actionError = nil
						Task {
							await store.deleteWorkflow(wf.id)
							if store.workflow(wf.id) == nil {
								nav.workflowID = store.workflows.first?.id
							}
						}
					}
					Button("Abbrechen", role: .cancel) {}
				} message: {
					Text("„\(wf.title)“ und alle seine Schritte werden dauerhaft entfernt.")
				}
				.confirmationDialog(
					"Workflow zurücksetzen?",
					isPresented: $confirmReset,
					titleVisibility: .visible
				) {
					Button("Zurücksetzen", role: .destructive) {
						actionError = nil
						Task { await store.resetWorkflow(wf.id) }
					}
					Button("Abbrechen", role: .cancel) {}
				} message: {
					Text(resetMessage(wf))
				}
				.confirmationDialog(
					"Schritt löschen?",
					isPresented: Binding(
						get: { stepDeleteCandidate != nil },
						set: { if !$0 { stepDeleteCandidate = nil } }
					),
					titleVisibility: .visible
				) {
					Button("Löschen", role: .destructive) {
						if let step = stepDeleteCandidate {
							stepDeleteCandidate = nil
							deleteStep(wf, step)
						}
					}
					Button("Abbrechen", role: .cancel) { stepDeleteCandidate = nil }
				} message: {
					if let step = stepDeleteCandidate {
						Text("„\(step.title)“ wird aus dem Workflow entfernt.")
					}
				}
			} else {
				EmptyStateView(
					title: "Workflow nicht gefunden",
					systemImage: "questionmark.circle",
					description: "Vielleicht wurde er gelöscht.")
			}
		}
	}

	// MARK: – Kopf

	/// Kopf der Detailansicht: Titel mit Aktionen, darunter der Fortschritt.
	@ViewBuilder
	private func detailHeader(_ wf: Workflow) -> some View {
		let pinned = focusWorkflowId == wf.id

		VStack(alignment: .leading, spacing: DS.Space.sm) {
			HStack(alignment: .center, spacing: DS.Space.sm) {
				Text(wf.title)
					.font(.title2.weight(.semibold))
					.foregroundStyle(DS.textPrimary)
					.accessibilityAddTraits(.isHeader)

				Spacer(minLength: DS.Space.sm)

				Button {
					focusWorkflowId = pinned ? "" : wf.id
				} label: {
					Label(
						pinned ? "Angeheftet" : "Anheften",
						systemImage: pinned ? "pin.fill" : "pin")
						.foregroundStyle(pinned ? DS.accent : DS.textSecondary)
				}
				.ghostButton()
				.fixedSize()
				.help(pinned ? "Aus der Menüleiste entfernen" : "In der Menüleiste anzeigen")
				.accessibilityIdentifier("workflow.menubar")

				workflowMenu(wf)
			}

			WorkflowProgressText(workflow: wf)

			if !wf.steps.isEmpty {
				ProgressView(value: wf.progress)
					.progressViewStyle(.linear)
					.tint(wf.allStepsDone ? DS.success : DS.accent)
					.accessibilityLabel("Fortschritt")
			}
		}
		.padding(.horizontal, DS.Space.xl)
		.padding(.top, DS.Space.lg)
		.padding(.bottom, DS.Space.md)
	}

	/// Seltene Aktionen für den ganzen Workflow.
	private func workflowMenu(_ wf: Workflow) -> some View {
		Menu {
			Button("Bearbeiten …") { editing = true }
			Button("Fortschritt zurücksetzen …") { confirmReset = true }
				.disabled(!wf.steps.contains(where: \.done))
			Divider()
			Button("Workflow löschen …", role: .destructive) { confirmDelete = true }
		} label: {
			Image(systemName: "ellipsis.circle")
				.font(.title3)
				.foregroundStyle(DS.textSecondary)
				.padding(DS.Space.xs)
				.contentShape(Rectangle())
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize()
		.help("Weitere Aktionen")
		.accessibilityLabel("Weitere Aktionen")
	}

	private func resetMessage(_ wf: Workflow) -> String {
		let done = wf.steps.filter(\.done).count
		if done == 1 { return "1 erledigter Schritt wird wieder geöffnet." }
		return "\(done) von \(wf.steps.count) erledigten Schritten werden wieder geöffnet."
	}

	// MARK: – Inhalt

	@ViewBuilder
	private func detailBody(_ wf: Workflow) -> some View {
		let nextID = highlightedStepID(wf)
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.md) {
				// „Erneut versuchen“ lädt nur die Liste neu – bei
				// gescheiterten Schritt-Aktionen hilft das nicht.
				if let err = actionError {
					ErrorBanner(message: err)
				} else if let err = store.workflowsError {
					ErrorBanner(message: err, retry: {
						Task { await store.loadWorkflows() }
					})
				}

				if !wf.notes.isEmpty {
					notesCard(wf.notes)
				}

				stepsCard(wf, nextStepId: nextID)

				if wf.allStepsDone {
					completionBanner
				}
			}
			.padding(DS.Space.xl)
			.frame(maxWidth: 720, alignment: .leading)
			.frame(maxWidth: .infinity, alignment: .topLeading)
		}
		.refreshable { await store.loadWorkflows() }
	}

	/// Notizen als block-zitierte, dezente Fläche.
	@ViewBuilder
	private func notesCard(_ notes: String) -> some View {
		HStack(alignment: .top, spacing: DS.Space.md) {
			RoundedRectangle(cornerRadius: DS.Radius.pill)
				.fill(DS.border)
				.frame(width: 3)
			Text(notes)
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
		}
		.padding(DS.Space.md)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(
			RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
				.fill(DS.fillSubtle)
		)
	}

	/// Der nächste offene Schritt: bevorzugt `activeStepId`, sonst der erste
	/// offene Schritt. Genau dieser eine Schritt wird hervorgehoben.
	private func highlightedStepID(_ wf: Workflow) -> String? {
		if let active = wf.activeStepId,
		   let step = wf.steps.first(where: { $0.id == active }),
		   !step.done {
			return active
		}
		return wf.steps.first(where: { !$0.done })?.id
	}

	/// Alle Schritte samt Eingabezeile in einer Karte.
	private func stepsCard(_ wf: Workflow, nextStepId: String?) -> some View {
		VStack(spacing: 0) {
			ForEach(wf.steps, id: \.id) { step in
				stepRow(wf, step: step, isNext: step.id == nextStepId)
				Divider().overlay(DS.border)
			}
			addStepRow(wf)
		}
		// Zeilenflächen an den runden Ecken der Karte abschneiden.
		.clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
		.dsCard()
	}

	/// Eine Schritt-Zeile: Haken-Kreis, Titel (inline umbenennbar) und
	/// ein Menü für die übrigen Aktionen.
	@ViewBuilder
	private func stepRow(_ wf: Workflow, step: WorkflowStep, isNext: Bool) -> some View {
		HStack(spacing: DS.Space.md) {
			Button {
				actionError = nil
				Task { await store.toggleStep(workflowId: wf.id, stepId: step.id) }
			} label: {
				Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
					.font(.title3)
					.foregroundStyle(step.done ? DS.success : DS.textTertiary)
			}
			.buttonStyle(.plain)
			.help(step.done ? "Als offen markieren" : "Als erledigt markieren")
			.accessibilityLabel(step.done ? "Schritt als offen markieren" : "Schritt als erledigt markieren")

			if editingStepId == step.id {
				renameControls(wf)
			} else {
				Text(step.title)
					.font(DS.Typo.rowTitle)
					.strikethrough(step.done)
					.foregroundStyle(step.done ? DS.textSecondary : DS.textPrimary)

				Spacer(minLength: DS.Space.sm)

				if isNext {
					Text("Als Nächstes")
						.font(DS.Typo.metaStrong)
						.foregroundStyle(DS.accent)
				}

				Menu {
					stepActions(step)
				} label: {
					Image(systemName: "ellipsis")
						.foregroundStyle(DS.textTertiary)
						.frame(width: 24, height: 20)
						.contentShape(Rectangle())
				}
				.menuStyle(.button)
				.buttonStyle(.plain)
				.menuIndicator(.hidden)
				.fixedSize()
				.help("Schritt-Aktionen")
				.accessibilityLabel("Aktionen für „\(step.title)“")
			}
		}
		.padding(.horizontal, DS.Space.md)
		.padding(.vertical, DS.Space.sm)
		.frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
		.background(isNext ? DS.tintSoft : Color.clear)
		.contentShape(Rectangle())
		.contextMenu {
			if editingStepId != step.id {
				stepActions(step)
			}
		}
	}

	/// Gemeinsame Punkte für ellipsis-Menü und Kontextmenü.
	@ViewBuilder
	private func stepActions(_ step: WorkflowStep) -> some View {
		Button("Umbenennen") { startStepRename(step) }
			.disabled(renameBusy)
		Button("Löschen …", role: .destructive) { stepDeleteCandidate = step }
	}

	/// Eingabefeld samt Übernehmen/Abbrechen während des Umbenennens.
	@ViewBuilder
	private func renameControls(_ wf: Workflow) -> some View {
		TextField("Schrittstitel", text: $stepDraft)
			.font(DS.Typo.rowTitle)
			.focused($renameFocused)
			.disabled(renameBusy)
			.onSubmit { commitStepRename(wf) }
			.onExitCommand { cancelStepRename() }
		if renameBusy {
			ProgressView().controlSize(.small)
		} else {
			Button {
				commitStepRename(wf)
			} label: {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(DS.accent)
			}
			.buttonStyle(.plain)
			.disabled(stepDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
			.help("Umbenennen übernehmen")
			.accessibilityLabel("Umbenennen übernehmen")
			Button {
				cancelStepRename()
			} label: {
				Image(systemName: "xmark.circle")
					.foregroundStyle(DS.textTertiary)
			}
			.buttonStyle(.plain)
			.help("Umbenennen abbrechen")
			.accessibilityLabel("Umbenennen abbrechen")
		}
	}

	/// Letzte Zeile der Karte: Feld für den nächsten Schritt (Enter speichert).
	@ViewBuilder
	private func addStepRow(_ wf: Workflow) -> some View {
		HStack(spacing: DS.Space.md) {
			Image(systemName: "plus")
				.font(.title3)
				.foregroundStyle(DS.textTertiary)
				.accessibilityHidden(true)
			TextField(
				wf.steps.isEmpty ? "Ersten Schritt hinzufügen" : "Schritt hinzufügen",
				text: $newStepTitle)
				.textFieldStyle(.plain)
				.font(DS.Typo.rowTitle)
				.onSubmit { addStep(wf) }
			if stepBusy {
				ProgressView().controlSize(.small)
			} else if !newStepTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				Button {
					addStep(wf)
				} label: {
					Image(systemName: "checkmark.circle.fill")
						.font(.title3)
						.foregroundStyle(DS.accent)
				}
				.buttonStyle(.plain)
				.help("Schritt hinzufügen")
				.accessibilityLabel("Schritt hinzufügen")
			}
		}
		.padding(.horizontal, DS.Space.md)
		.padding(.vertical, DS.Space.sm)
		.frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
	}

	/// Schlichte Abschlusszeile, wenn alle Schritte erledigt sind.
	private var completionBanner: some View {
		HStack(spacing: DS.Space.sm) {
			Image(systemName: "checkmark.seal.fill")
				.foregroundStyle(DS.success)
			Text("Komplett erledigt")
				.foregroundStyle(DS.textSecondary)
		}
		.font(.callout)
		.padding(.horizontal, DS.Space.md)
	}

	// MARK: – Schritt-Aktionen

	private func startStepRename(_ step: WorkflowStep) {
		actionError = nil
		editingStepId = step.id
		stepDraft = step.title
		focusRenameField()
	}

	private func cancelStepRename() {
		guard !renameBusy else { return }
		editingStepId = nil
		actionError = nil
	}

	/// Fokus erst setzen, wenn das Feld (wieder) bedienbar ist.
	private func focusRenameField() {
		Task { @MainActor in
			try? await Task.sleep(for: .milliseconds(120))
			renameFocused = true
		}
	}

	private func commitStepRename(_ wf: Workflow) {
		let trimmed = stepDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !renameBusy, !trimmed.isEmpty, let stepId = editingStepId else { return }
		guard wf.steps.first(where: { $0.id == stepId })?.title != trimmed else {
			editingStepId = nil
			return
		}
		renameBusy = true
		actionError = nil
		Task {
			let failure = await store.renameStep(
				workflowId: wf.id, stepId: stepId, title: trimmed)
			renameBusy = false
			// Bei Fehler bleibt das Feld mit dem Entwurf offen.
			if let failure {
				actionError = failure
				focusRenameField()
			} else {
				editingStepId = nil
			}
		}
	}

	private func addStep(_ wf: Workflow) {
		let trimmed = newStepTitle.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty, !stepBusy else { return }
		stepBusy = true
		actionError = nil
		Task {
			let failure = await store.addStep(workflowId: wf.id, title: trimmed)
			// Bei Fehler bleibt die Eingabe stehen, damit sie korrigiert werden kann.
			if let failure {
				actionError = failure
			} else if newStepTitle.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed {
				newStepTitle = ""
			}
			stepBusy = false
		}
	}

	private func deleteStep(_ wf: Workflow, _ step: WorkflowStep) {
		actionError = nil
		Task {
			if let failure = await store.deleteStep(workflowId: wf.id, stepId: step.id) {
				actionError = failure
			}
		}
	}
}
