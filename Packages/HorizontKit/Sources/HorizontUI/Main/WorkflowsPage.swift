#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Workflows: jede Seite ist ein Workflow mit seinen Schritten, geblättert wird
/// wie auf der Startseite. „Alle Workflows“ steht breit rechts daneben, schmal
/// darunter.
struct WorkflowsPage: View {
	let store: any HorizonStore
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.horizontalSizeClass) private var horizontal
	@Environment(\.horizonHidesComposer) private var hidesComposer
	@Environment(\.scenePhase) private var scenePhase

	/// Workflow, dessen Live-Aktivität gerade läuft.
	@State private var focusID: String?
	@State private var focusBusy = false
	@State private var confirmDelete = false
	@State private var confirmReset = false

	private var pager: PeriodPager { nav.workflowPager }
	private var inset: CGFloat { DS.pageInset(horizontal) }

	private func workflow(at page: Int) -> Workflow? {
		nav.workflowID(at: page).flatMap(store.workflow)
	}

	var body: some View {
		Group {
			if let current = nav.workflowID.flatMap(store.workflow) {
				content(current)
			} else {
				VStack(alignment: .leading, spacing: 0) {
					PageTitle("Workflows.").pageTitlePlacement()
					if store.workflowsBusy {
						ProgressView()
							.frame(maxWidth: .infinity, maxHeight: .infinity)
							.accessibilityLabel("Workflows werden geladen")
					} else {
						ScrollView {
							EmptyStateView(
								title: "Keine Workflows",
								systemImage: "checklist",
								description: store.workflowsError
									?? "Lege einen Workflow an, um Abläufe Schritt für Schritt abzuhaken.",
								actionTitle: "Neuer Workflow",
								action: { nav.sheet = .workflow(nil) })
						}
						.refreshable { await store.loadWorkflows() }
					}
				}
				.padding(.horizontal, inset)
			}
		}
		.task {
			focusID = WorkflowActivityController.runningWorkflowId()
			if store.workflows.isEmpty { await store.loadWorkflows() }
		}
		.onChange(of: scenePhase) { _, phase in
			// Vom Sperrbildschirm aus kann die Aktivität beendet worden sein.
			if phase == .active { focusID = WorkflowActivityController.runningWorkflowId() }
		}
		.onChange(of: store.workflows.map(\.id), initial: true) { _, ids in nav.updateWorkflows(ids) }
	}

	private func content(_ current: Workflow) -> some View {
		GeometryReader { geometry in
			let wide = geometry.size.width >= 700
			VStack(alignment: .leading, spacing: 0) {
				PagedTitle(pager: pager) { page in
					workflow(at: page).map { PageTitle($0.title, accent: $0.progressLabel) }
				} controls: {
					if wide {
						HStack(spacing: 0) {
							focusButton(current)
							workflowMenu(current)
							arrows
						}
					}
				}
				.padding(.horizontal, inset)
				if !wide {
					HStack(spacing: 0) {
						focusButton(current)
						workflowMenu(current)
						Spacer(minLength: 0)
						arrows
					}
					// Die Symbole stehen bündig mit dem Seitenrand.
					.padding(.horizontal, inset - DS.Space.md)
					.foregroundStyle(DS.textSecondary)
				}
				Group {
					if wide {
						HStack(alignment: .top, spacing: 36) {
							PeriodPages(pager: pager) { page in
								stepsScroll(page)
							}
							ScrollView { list.padding(.bottom, DS.Space.lg) }
								.scrollBounceBehavior(.basedOnSize)
								.frame(width: min(320, geometry.size.width * 0.3))
								.padding(.trailing, inset)
						}
					} else {
						narrow
					}
				}
				.fadingBottom(overflow: inset)
				StepComposer(store: store, workflowID: current.id)
					// Jeder Workflow hat seinen eigenen Entwurf.
					.id(current.id)
					.dismissesKeyboardOnOutsideTap()
					.composerPlacement()
					.padding(.horizontal, inset)
					.swipesSections(enabled: !hidesComposer)
					.frame(maxHeight: hidesComposer ? 0 : nil)
					.opacity(hidesComposer ? 0 : 1)
			}
			.periodSwipe(pager)
		}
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

	// MARK: – Aufbau

	private func stepsScroll(_ page: Int) -> some View {
		ScrollView {
			Group {
				if let workflow = workflow(at: page) {
					WorkflowSteps(store: store, workflow: workflow, page: page)
						// Eigene Identität je Workflow: Entwürfe wandern nicht mit.
						.id(workflow.id)
				}
			}
			.padding(.horizontal, inset)
			.padding(.bottom, DS.Space.lg)
		}
		.scrollDismissesKeyboard(.interactively)
		.refreshable { await store.loadWorkflows() }
	}

	/// Eine Liste für alle Seiten: Nur die Schritte fliegen, „Alle Workflows“ bleibt.
	private var narrow: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.xl) {
				ZStack(alignment: .topLeading) {
					ForEach(pager.visible, id: \.self) { page in
						if let workflow = workflow(at: page) {
							WorkflowSteps(store: store, workflow: workflow, page: page)
								.id(workflow.id)
								.allowsHitTesting(page == pager.goal)
								.accessibilityHidden(page != pager.goal)
						}
					}
				}
				list
			}
			.padding(.horizontal, inset)
			.padding(.bottom, DS.Space.lg)
		}
		.scrollDismissesKeyboard(.interactively)
		.refreshable { await store.loadWorkflows() }
	}

	private var list: some View {
		VStack(alignment: .leading, spacing: DS.Space.xxs) {
			DayHeading("Alle Workflows")
			ForEach(store.workflows) { workflow in
				WorkflowListRow(workflow: workflow, isSelected: workflow.id == nav.workflowID) {
					nav.openWorkflow(workflow.id)
				}
			}
			Button {
				nav.sheet = .workflow(nil)
			} label: {
				Label("Neuer Workflow", systemImage: "plus")
					.font(DS.Typo.entry)
					.frame(maxWidth: .infinity, minHeight: DS.touchTarget, alignment: .leading)
					.padding(.horizontal, DS.Space.sm)
					.contentShape(Rectangle())
			}
			.buttonStyle(HoverableRowStyle())
			.foregroundStyle(DS.textSecondary)
			// Der Text der Zeilen beginnt unter der Überschrift, nicht ihre Fläche.
			.padding(.horizontal, -DS.Space.sm)
			.accessibilityIdentifier("workflow.new")
		}
	}

	// MARK: – Aktionen neben der Überschrift

	private var arrows: some View {
		PageArrows(pager: pager) { workflow(at: $0)?.title ?? "" }
	}

	/// Fokus: der nächste Schritt als Live-Aktivität auf dem Sperrbildschirm.
	/// Entspricht „In der Menüleiste anzeigen“ auf dem Mac.
	@ViewBuilder
	private func focusButton(_ workflow: Workflow) -> some View {
		if WorkflowActivityController.isSupported {
			let running = focusID == workflow.id
			let title = running ? "Fokus beenden" : "Fokus starten"
			Button {
				toggleFocus(workflow)
			} label: {
				Image(systemName: running ? "smallcircle.filled.circle" : "target")
					.foregroundStyle(running ? DS.accent : DS.textSecondary)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.disabled(focusBusy)
			.accessibilityLabel(title)
			.accessibilityIdentifier("workflow.focus")
		}
	}

	private func toggleFocus(_ workflow: Workflow) {
		guard !focusBusy else { return }
		focusBusy = true
		Task {
			if focusID == workflow.id {
				await WorkflowActivityController.endAll()
			} else if let error = await WorkflowActivityController.start(workflow, accent: DS.accentDark) {
				store.actionError = error
			}
			focusID = WorkflowActivityController.runningWorkflowId()
			focusBusy = false
		}
	}

	/// Seltene Aktionen für den ganzen Workflow.
	private func workflowMenu(_ workflow: Workflow) -> some View {
		Menu {
			Button("Bearbeiten …", systemImage: "pencil") { nav.sheet = .workflow(workflow) }
			Button("Fortschritt zurücksetzen …", systemImage: "arrow.counterclockwise") { confirmReset = true }
				.disabled(!workflow.steps.contains(where: \.done))
			Divider()
			Button("Workflow löschen …", systemImage: "trash", role: .destructive) { confirmDelete = true }
		} label: {
			Image(systemName: "ellipsis")
				.foregroundStyle(DS.textSecondary)
				.frame(width: DS.touchTarget, height: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.accessibilityLabel("Weitere Aktionen")
		.accessibilityIdentifier("workflow.menu")
	}

	private func resetMessage(_ workflow: Workflow) -> String {
		let done = workflow.steps.filter(\.done).count
		if done == 1 { return "1 erledigter Schritt wird wieder geöffnet." }
		return "\(done) von \(workflow.steps.count) erledigten Schritten werden wieder geöffnet."
	}
}

extension Workflow {
	/// Alle vorhandenen Schritte sind erledigt.
	fileprivate var allStepsDone: Bool { !steps.isEmpty && steps.allSatisfy(\.done) }

	fileprivate var progressLabel: String {
		if steps.isEmpty { return "Noch keine Schritte" }
		if allStepsDone { return "Erledigt" }
		return "\(steps.filter(\.done).count) von \(steps.count) erledigt"
	}
}

/// Workflow-Zeile: Titel, rechts erledigte und alle Schritte.
private struct WorkflowListRow: View {
	let workflow: Workflow
	let isSelected: Bool
	let action: () -> Void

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
			.frame(minHeight: DS.touchTarget)
			.background(isSelected ? DS.tintSoft : Color.clear,
			            in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
			.contentShape(Rectangle())
		}
		.buttonStyle(HoverableRowStyle())
		.padding(.horizontal, -DS.Space.sm)
		.accessibilityLabel("\(workflow.title), \(workflow.progressLabel)")
		.accessibilityIdentifier("workflow.\(workflow.id)")
		.accessibilityAddTraits(isSelected ? .isSelected : [])
	}
}

/// Schritte eines Workflows, eine Seite der Ansicht.
private struct WorkflowSteps: View {
	let store: any HorizonStore
	let workflow: Workflow
	let page: Int

	@Environment(HorizonNavigation.self) private var nav
	// Umbenennen in der Zeile, Löschen mit Rückfrage.
	@State private var editingStepID: String?
	@State private var draft = ""
	@State private var renameBusy = false
	@FocusState private var renameFocused: Bool
	@State private var deleteCandidate: WorkflowStep?

	var body: some View {
		let nextID = highlightedStepID
		VStack(alignment: .leading, spacing: 0) {
			DayHeading("Schritte", emphasized: true)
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
					.frame(minHeight: DS.touchTarget)
					.periodFlight(nav.workflowPager, index: page, row: 1)
			}
			ForEach(Array(workflow.steps.enumerated()), id: \.element.id) { row, step in
				stepRow(step, isNext: step.id == nextID)
					.periodFlight(nav.workflowPager, index: page, row: row + 1)
			}
		}
		.frame(maxWidth: 720, alignment: .leading)
		.frame(maxWidth: .infinity, alignment: .leading)
		.confirmationDialog("Schritt löschen?", isPresented: Binding(
			get: { deleteCandidate != nil },
			set: { if !$0 { deleteCandidate = nil } }
		), titleVisibility: .visible, presenting: deleteCandidate) { step in
			Button("Löschen", role: .destructive) { delete(step) }
			Button("Abbrechen", role: .cancel) {}
		} message: { step in
			Text("„\(step.title)“ wird aus dem Workflow entfernt.")
		}
	}

	/// Der nächste offene Schritt: bevorzugt `activeStepId`, sonst der erste offene.
	private var highlightedStepID: String? {
		let open = workflow.steps.filter { !$0.done }
		return (open.first { $0.id == workflow.activeStepId } ?? open.first)?.id
	}

	private func stepRow(_ step: WorkflowStep, isNext: Bool) -> some View {
		HStack(spacing: 6) {
			Button {
				Task { await store.toggleStep(workflowId: workflow.id, stepId: step.id) }
			} label: {
				ItemTaskStatus(completed: step.done)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			// Der Haken steht bündig unter der Überschrift.
			.padding(.horizontal, -10)
			.padding(.trailing, 6)
			.accessibilityLabel(step.done ? "Als offen markieren: \(step.title)" : "Als erledigt markieren: \(step.title)")
			.accessibilityIdentifier("step.toggle.\(step.id)")

			if editingStepID == step.id {
				renameControls
			} else {
				VStack(alignment: .leading, spacing: DS.Space.xxs) {
					Text(step.title)
						.font(DS.Typo.entry.weight(isNext ? .semibold : .regular))
						.strikethrough(step.done)
						.foregroundStyle(step.done ? DS.textTertiary : DS.textPrimary)
					if isNext {
						Text("Als Nächstes")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.accent)
					}
				}
				.padding(.vertical, DS.Space.xs)
				Spacer(minLength: DS.Space.sm)
				Menu {
					actions(step)
				} label: {
					Image(systemName: "ellipsis")
						.foregroundStyle(DS.textSecondary)
						.frame(width: DS.touchTarget, height: DS.touchTarget)
						.contentShape(Rectangle())
				}
				.padding(.trailing, -DS.Space.md)
				.accessibilityLabel("Aktionen für „\(step.title)“")
				.accessibilityIdentifier("step.menu.\(step.id)")
			}
		}
		.frame(maxWidth: .infinity, minHeight: DS.touchTarget, alignment: .leading)
		.contentShape(Rectangle())
		.contextMenu {
			if editingStepID != step.id { actions(step) }
		}
	}

	/// Gemeinsame Punkte für „…“ und langes Drücken.
	@ViewBuilder
	private func actions(_ step: WorkflowStep) -> some View {
		Button("Umbenennen", systemImage: "pencil") { startRename(step) }
			.disabled(renameBusy)
		Button("Löschen …", systemImage: "trash", role: .destructive) { deleteCandidate = step }
	}

	@ViewBuilder
	private var renameControls: some View {
		TextField("Schritttitel", text: $draft)
			.accessibilityLabel("Schritttitel")
			.font(DS.Typo.entry)
			.dsField()
			.focused($renameFocused)
			.disabled(renameBusy)
			.submitLabel(.done)
			.onSubmit(commitRename)
			.accessibilityIdentifier("step.rename")
		if renameBusy {
			ProgressView().frame(width: DS.touchTarget)
		} else {
			Button(action: commitRename) {
				Image(systemName: "checkmark.circle.fill")
					.font(.title3)
					.foregroundStyle(DS.accent)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
			}
			.buttonStyle(.plain)
			.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
			.accessibilityLabel("Umbenennen übernehmen")
			Button {
				editingStepID = nil
			} label: {
				Image(systemName: "xmark.circle")
					.font(.title3)
					.foregroundStyle(DS.textTertiary)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
			}
			.buttonStyle(.plain)
			.accessibilityLabel("Umbenennen abbrechen")
		}
	}

	private func startRename(_ step: WorkflowStep) {
		editingStepID = step.id
		draft = step.title
		focusRenameField()
	}

	/// Fokus erst setzen, wenn das Feld (wieder) bedienbar ist.
	private func focusRenameField() {
		Task { @MainActor in
			try? await Task.sleep(for: .milliseconds(350))
			renameFocused = true
		}
	}

	private func commitRename() {
		let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !renameBusy, !title.isEmpty, let stepID = editingStepID else { return }
		guard workflow.steps.first(where: { $0.id == stepID })?.title != title else {
			editingStepID = nil
			return
		}
		renameBusy = true
		Task {
			let failure = await store.renameStep(workflowId: workflow.id, stepId: stepID, title: title)
			renameBusy = false
			// Bei Fehler bleibt das Feld mit dem Entwurf offen.
			if let failure {
				store.actionError = failure
				focusRenameField()
			} else {
				editingStepID = nil
			}
		}
	}

	private func delete(_ step: WorkflowStep) {
		Task {
			if let failure = await store.deleteStep(workflowId: workflow.id, stepId: step.id) {
				store.actionError = failure
			}
		}
	}
}

/// Eingabezeile für den nächsten Schritt, wie auf der Startseite.
private struct StepComposer: View {
	let store: any HorizonStore
	let workflowID: String
	@Environment(HorizonNavigation.self) private var nav
	@FocusState private var focused: Bool
	@State private var saving = false

	/// Liegt in der Navigation und bleibt so beim Bereichswechsel.
	private var text: String {
		get { nav.stepDrafts[workflowID] ?? "" }
		nonmutating set { nav.stepDrafts[workflowID] = newValue }
	}
	private var title: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

	var body: some View {
		HStack(spacing: DS.Space.md) {
			Image(systemName: "plus")
				.foregroundStyle(DS.accent)
				.accessibilityHidden(true)
			TextField("Neuer Schritt", text: Binding(get: { text }, set: { text = $0 }), prompt: dsPrompt("Neuer Schritt"))
				.accessibilityLabel("Neuer Schritt")
				.textFieldStyle(.plain)
				.foregroundStyle(DS.textPrimary)
				.focused($focused)
				.submitLabel(.done)
				.onSubmit(add)
				.disabled(saving)
				.accessibilityIdentifier("workflow.composer")
			if !title.isEmpty {
				Button(action: add) {
					Image(systemName: "arrow.up")
						.font(.body.weight(.semibold))
						.foregroundStyle(DS.onAccent)
						.frame(width: 32, height: 32)
						.background(DS.accent, in: Circle())
						.frame(width: DS.touchTarget, height: DS.touchTarget)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.padding(.trailing, -DS.Space.md)
				.disabled(saving)
				.accessibilityLabel("Schritt hinzufügen")
				.accessibilityIdentifier("workflow.composer.add")
			}
		}
		.composerField(focused: focused)
		.onTapGesture { focused = true }
	}

	private func add() {
		guard !saving, !title.isEmpty else { return }
		let title = title
		saving = true
		Task {
			// Bei Fehler bleibt die Eingabe stehen.
			if let failure = await store.addStep(workflowId: workflowID, title: title) {
				store.actionError = failure
			} else {
				text = ""
			}
			saving = false
		}
	}
}
#endif
