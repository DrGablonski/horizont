import HorizontKit
import SwiftUI

/// Workflows: jede Seite ist ein Workflow mit seinen Schritten, geblättert wird
/// wie auf der Startseite. Rechts steht die Liste aller Workflows.
struct WorkflowsView: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav

	/// Angehefteter Workflow der Menüleiste (siehe MenuBarRootView).
	@AppStorage(WorkflowEditorView.focusMenuKey) private var focusWorkflowId: String = ""
	@State private var editing = false
	@State private var confirmDelete = false
	@State private var confirmReset = false
	@State private var metrics = PeriodListMetrics()

	private static let space = "workflows"

	private var pager: PeriodPager { nav.workflowPager }

	private func workflow(at page: Int) -> Workflow? {
		nav.workflowID(at: page).flatMap(store.workflow)
	}

	var body: some View {
		Group {
			if let current = nav.workflowID.flatMap(store.workflow) {
				content(current)
			} else {
				VStack(alignment: .leading, spacing: 0) {
					PageTitle(title: "Workflows.").pageTitlePlacement()
					if store.workflowsBusy {
						ProgressView()
							.controlSize(.small)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
							.accessibilityLabel("Workflows werden geladen")
					} else {
						EmptyStateView(
							title: "Keine Workflows",
							systemImage: "checklist",
							description: store.workflowsError
								?? "Lege einen Workflow an, um Abläufe Schritt für Schritt abzuhaken.",
							actionTitle: "Neuer Workflow",
							action: { nav.newWorkflow() })
					}
				}
				.padding(.horizontal, DS.pageInset)
			}
		}
		.task { if store.workflows.isEmpty { await store.loadWorkflows() } }
		.onChange(of: store.workflows.map(\.id), initial: true) { _, ids in nav.updateWorkflows(ids) }
	}

	private func content(_ current: Workflow) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			PagedTitle(pager: pager) { page in
				workflow(at: page).map { PageTitle(title: $0.title, accent: $0.progressLabel) }
			} controls: {
				HStack(spacing: DS.Space.xxs) {
					pinButton(current)
					workflowMenu(current)
					PageArrows(pager: pager, showsNames: false) { workflow(at: $0)?.title ?? "" }
				}
			}
			GeometryReader { geometry in
				HStack(alignment: .top, spacing: 36) {
					ZStack(alignment: .topLeading) {
						ForEach(pager.visible, id: \.self) { page in
							if let workflow = workflow(at: page) {
								WorkflowSteps(workflow: workflow, page: page, space: Self.space) {
									metrics.contents[page] = $0
								}
								// Eigene Identität je Workflow: Entwürfe wandern nicht mit.
								.id(workflow.id)
							}
						}
					}
					.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
					// Vor dem negativen Rand: links geht es bis zum Fensterrand, rechts
					// bleibt die Kante vor der Liste.
					.clipped()
					.padding(.leading, -DS.pageInset)
					.onFrame(in: Self.space) { metrics.frame = $0 }
					list.frame(width: min(320, geometry.size.width * 0.3))
				}
			}
			.fadingBottom(overflow: DS.pageInset)
			StepComposer(workflowID: current.id).composerPlacement()
		}
		.padding(.horizontal, DS.pageInset)
		.coordinateSpace(.named(Self.space))
		.background { PeriodScrollCatcher(pager: pager, metrics: metrics) }
		.clipped()
		.sheet(isPresented: $editing) { WorkflowEditorView(workflow: current) }
		.confirmationDialog("Workflow löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
			Button("Löschen", role: .destructive) { Task { await store.deleteWorkflow(current.id) } }
			Button("Abbrechen", role: .cancel) {}
		} message: {
			Text("„\(current.title)“ und alle seine Schritte werden dauerhaft entfernt.")
		}
		.confirmationDialog("Workflow zurücksetzen?", isPresented: $confirmReset, titleVisibility: .visible) {
			Button("Zurücksetzen", role: .destructive) { Task { await store.resetWorkflow(current.id) } }
			Button("Abbrechen", role: .cancel) {}
		} message: {
			Text(resetMessage(current))
		}
	}

	// MARK: – Liste

	private var list: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			WorkflowColumnTitle("Alle Workflows")
			ScrollView {
				VStack(spacing: DS.Space.xxs) {
					ForEach(store.workflows) { workflow in
						WorkflowRow(workflow: workflow, isSelected: workflow.id == nav.workflowID) {
							nav.openWorkflow(workflow.id)
						}
					}
					Button {
						nav.newWorkflow()
					} label: {
						Label("Neuer Workflow", systemImage: "plus")
							.font(DS.Typo.entry)
							.frame(maxWidth: .infinity, alignment: .leading)
							.padding(DS.Space.sm)
							.contentShape(Rectangle())
					}
					.buttonStyle(HoverableRowStyle())
					.foregroundStyle(DS.textSecondary)
					.accessibilityIdentifier("workflow.new")
				}
				.padding(.bottom, DS.Space.lg)
				.onFrame(in: Self.space) { metrics.sideContent = $0 }
			}
			.scrollBounceBehavior(.basedOnSize)
			// Der Text der Zeilen beginnt unter der Überschrift, nicht ihre Hover-Fläche.
			.padding(.horizontal, -DS.Space.sm)
			.onFrame(in: Self.space) { metrics.sideFrame = $0 }
		}
	}

	// MARK: – Aktionen neben der Überschrift

	private func pinButton(_ workflow: Workflow) -> some View {
		let pinned = focusWorkflowId == workflow.id
		let title = pinned ? "Aus der Menüleiste entfernen" : "In der Menüleiste anzeigen"
		return Button {
			focusWorkflowId = pinned ? "" : workflow.id
		} label: {
			Image(systemName: pinned ? "pin.fill" : "pin")
				.foregroundStyle(pinned ? DS.accent : DS.textSecondary)
				.frame(minHeight: 20)
		}
		.ghostButton()
		.help(title)
		.accessibilityLabel(title)
		.accessibilityIdentifier("workflow.menubar")
	}

	/// Seltene Aktionen für den ganzen Workflow.
	private func workflowMenu(_ workflow: Workflow) -> some View {
		Menu {
			Button("Bearbeiten …") { editing = true }
			Button("Fortschritt zurücksetzen …") { confirmReset = true }
				.disabled(!workflow.steps.contains(where: \.done))
			Divider()
			Button("Workflow löschen …", role: .destructive) { confirmDelete = true }
		} label: {
			Image(systemName: "ellipsis").frame(minWidth: 14, minHeight: 20)
		}
		.menuStyle(.button)
		.ghostButton()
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
}

private struct WorkflowColumnTitle: View {
	let text: String
	let emphasized: Bool

	init(_ text: String, emphasized: Bool = false) {
		self.text = text
		self.emphasized = emphasized
	}

	var body: some View {
		Text(text)
			.font(.system(size: 15, weight: .medium))
			.foregroundStyle(emphasized ? DS.textPrimary : DS.textSecondary)
			.accessibilityAddTraits(.isHeader)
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

// MARK: – Zeile in der Liste

/// Workflow-Zeile: Titel, rechts erledigte und alle Schritte.
private struct WorkflowRow: View {
	let workflow: Workflow
	let isSelected: Bool
	let action: () -> Void

	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
				Text(workflow.title)
					.font(DS.Typo.entry.weight(isSelected ? .medium : .regular))
					.foregroundStyle(isSelected ? DS.textPrimary : DS.textSecondary)
					.lineLimit(2)
					.multilineTextAlignment(.leading)
				Spacer(minLength: 0)
				if !workflow.steps.isEmpty {
					Text("\(workflow.steps.filter(\.done).count)/\(workflow.steps.count)")
						.font(.callout.monospacedDigit())
						.foregroundStyle(workflow.allStepsDone ? DS.success : DS.textTertiary)
				}
			}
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

// MARK: – Schritte

/// Schritte eines Workflows, eine Seite der Ansicht.
private struct WorkflowSteps: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	let workflow: Workflow
	let page: Int
	let space: String
	let onFrame: (CGRect) -> Void

	// Inline umbenennen, löschen mit Rückfrage
	@State private var editingStepId: String?
	@State private var stepDraft = ""
	@State private var renameBusy = false
	@FocusState private var renameFocused: Bool
	@State private var stepDeleteCandidate: WorkflowStep?
	@State private var hoveredStepId: String?

	var body: some View {
		let nextID = highlightedStepID
		ScrollViewReader { scroller in
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					WorkflowColumnTitle("Schritte", emphasized: true)
						.padding(.bottom, DS.Space.xs)
						.periodFlight(nav.workflowPager, index: page)
					if let error = store.workflowsError {
						ErrorBanner(message: error) { Task { await store.loadWorkflows() } }
							.padding(.bottom, DS.Space.md)
					}
					if !workflow.notes.isEmpty {
						Text(workflow.notes)
							.font(DS.Typo.entry)
							.foregroundStyle(DS.textSecondary)
							.textSelection(.enabled)
							.padding(.vertical, DS.Space.sm)
							.periodFlight(nav.workflowPager, index: page, row: 1)
					}
					if workflow.steps.isEmpty {
						Text("Füge unten den ersten Schritt hinzu.")
							.font(DS.Typo.entry)
							.foregroundStyle(DS.textTertiary)
							.frame(minHeight: 36)
							.periodFlight(nav.workflowPager, index: page, row: 1)
					}
					ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { row, step in
						stepRow(step, isNext: step.id == nextID)
							.periodFlight(nav.workflowPager, index: page, row: row + 1)
					}
				}
				.frame(maxWidth: 720, alignment: .leading)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.leading, DS.pageInset)
				.padding(.bottom, DS.Space.lg)
				.onFrame(in: space, onFrame)
			}
			.scrollBounceBehavior(.basedOnSize)
			// Ein neuer Schritt steht am Ende.
			.onChange(of: workflow.steps.count) { before, after in
				if after > before, let last = workflow.steps.last { withAnimation { scroller.scrollTo(last.id) } }
			}
		}
		.confirmationDialog("Schritt löschen?", isPresented: Binding(
			get: { stepDeleteCandidate != nil },
			set: { if !$0 { stepDeleteCandidate = nil } }
		), titleVisibility: .visible, presenting: stepDeleteCandidate) { step in
			Button("Löschen", role: .destructive) { deleteStep(step) }
			Button("Abbrechen", role: .cancel) {}
		} message: { step in
			Text("„\(step.title)“ wird aus dem Workflow entfernt.")
		}
	}

	/// Der nächste offene Schritt: bevorzugt `activeStepId`, sonst der erste
	/// offene Schritt. Genau dieser eine Schritt wird hervorgehoben.
	private var highlightedStepID: String? {
		let open = workflow.steps.filter { !$0.done }
		return (open.first { $0.id == workflow.activeStepId } ?? open.first)?.id
	}

	/// Eine Schritt-Zeile: Haken-Kreis, Titel (inline umbenennbar) und
	/// ein Menü für die übrigen Aktionen.
	@ViewBuilder
	private func stepRow(_ step: WorkflowStep, isNext: Bool) -> some View {
		HStack(spacing: 6) {
			Button {
				Task { await store.toggleStep(workflowId: workflow.id, stepId: step.id) }
			} label: {
				ItemTaskStatus(completed: step.done)
					.frame(width: 24, height: 24)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.help(step.done ? "Als offen markieren" : "Als erledigt markieren")
			.accessibilityLabel(step.done ? "Schritt als offen markieren" : "Schritt als erledigt markieren")

			if editingStepId == step.id {
				renameControls
			} else {
				Text(step.title)
					.font(DS.Typo.entry.weight(isNext ? .semibold : .regular))
					.strikethrough(step.done)
					.foregroundStyle(step.done ? DS.textTertiary : DS.textPrimary)

				Spacer(minLength: DS.Space.sm)

				if isNext {
					Text("Als Nächstes")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.accent)
				}

				Menu {
					stepActions(step)
				} label: {
					Image(systemName: "ellipsis")
						.foregroundStyle(DS.textSecondary)
						.frame(width: 24, height: 20)
						.contentShape(Rectangle())
				}
				.menuStyle(.button)
				.buttonStyle(.plain)
				.menuIndicator(.hidden)
				.fixedSize()
				.help("Schritt-Aktionen")
				.accessibilityLabel("Aktionen für „\(step.title)“")
				// Erscheint unter dem Mauszeiger, der Rechtsklick geht immer.
				.opacity(hoveredStepId == step.id ? 1 : 0)
			}
		}
		.padding(.vertical, DS.Space.xs)
		.frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
		.contentShape(Rectangle())
		// Haken stehen bündig unter der Überschrift.
		.padding(.leading, -4)
		.onHover { inside in
			if inside { hoveredStepId = step.id } else if hoveredStepId == step.id { hoveredStepId = nil }
		}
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
	private var renameControls: some View {
		TextField("Schritttitel", text: $stepDraft)
			.font(DS.Typo.entry)
			.dsField()
			.focused($renameFocused)
			.disabled(renameBusy)
			.onSubmit { commitStepRename() }
			.onExitCommand { cancelStepRename() }
		if renameBusy {
			ProgressView().controlSize(.small)
		} else {
			Button {
				commitStepRename()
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

	// MARK: – Schritt-Aktionen

	private func startStepRename(_ step: WorkflowStep) {
		editingStepId = step.id
		stepDraft = step.title
		focusRenameField()
	}

	private func cancelStepRename() {
		guard !renameBusy else { return }
		editingStepId = nil
	}

	/// Fokus erst setzen, wenn das Feld (wieder) bedienbar ist.
	private func focusRenameField() {
		Task { @MainActor in
			try? await Task.sleep(for: .milliseconds(120))
			renameFocused = true
		}
	}

	private func commitStepRename() {
		let trimmed = stepDraft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !renameBusy, !trimmed.isEmpty, let stepId = editingStepId else { return }
		guard workflow.steps.first(where: { $0.id == stepId })?.title != trimmed else {
			editingStepId = nil
			return
		}
		renameBusy = true
		Task {
			let failure = await store.renameStep(
				workflowId: workflow.id, stepId: stepId, title: trimmed)
			renameBusy = false
			// Bei Fehler bleibt das Feld mit dem Entwurf offen.
			if let failure {
				store.actionError = failure
				focusRenameField()
			} else {
				editingStepId = nil
			}
		}
	}

	private func deleteStep(_ step: WorkflowStep) {
		Task {
			if let failure = await store.deleteStep(workflowId: workflow.id, stepId: step.id) {
				store.actionError = failure
			}
		}
	}
}

// MARK: – Eingabezeile

/// Eingabezeile für den nächsten Schritt, wie auf der Startseite.
private struct StepComposer: View {
	@Environment(AppStore.self) private var store
	let workflowID: String
	@FocusState private var focused: Bool
	@State private var text = ""
	@State private var saving = false

	private var title: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

	var body: some View {
		HStack(spacing: DS.Space.md) {
			Image(systemName: "plus")
				.foregroundStyle(DS.accent)
				.accessibilityHidden(true)
			TextField("Neuer Schritt", text: $text, prompt: dsPrompt("Neuer Schritt"))
				.textFieldStyle(.plain)
				.focused($focused)
				.onSubmit(add)
				.onExitCommand { text = "" }
				.disabled(saving)
				.accessibilityIdentifier("workflow.composer")
			if !title.isEmpty {
				Button("Schritt hinzufügen", action: add)
					.buttonStyle(.plain)
					.fontWeight(.semibold)
					.foregroundStyle(DS.accent)
			}
		}
		.composerField(focused: focused)
		.onTapGesture { focused = true }
	}

	private func add() {
		guard !saving, !title.isEmpty else { return }
		let title = title, workflowID = workflowID
		saving = true
		Task {
			// Bei Fehler bleibt die Eingabe stehen.
			if let failure = await store.addStep(workflowId: workflowID, title: title) {
				store.actionError = failure
			} else {
				text = ""
			}
			saving = false
			focused = true
		}
	}
}
