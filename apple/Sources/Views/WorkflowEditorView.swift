import HorizontKit
import SwiftUI

/// Anlegen-/Bearbeiten-Dialog für Workflows als Sheet-Inhalt.
/// Ohne Workflow-Argument = Anlegen (Titel + Schritte, einer pro Zeile, wie in
/// der Web-App); mit Workflow = Bearbeiten (Titel + Notizen, via PATCH).
/// Speichert über store.createWorkflow bzw. store.updateWorkflowEdit; bei
/// Erfolg schließt sich der Dialog, sonst erscheint ein ErrorBanner.
/// Anheften an die Menüleiste liegt im Kopf der Workflow-Detailansicht.
struct WorkflowEditorView: View {
	/// UserDefaults-Schlüssel: ID des Workflows, der in der Menüleiste
	/// angezeigt wird (auswertet MenuBarRootView).
	static let focusMenuKey = "hz.focusWorkflowId"

	/// nil = neuer Workflow, sonst der zu bearbeitende.
	private let workflow: Workflow?

	@Environment(AppStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	@FocusState private var titleFocused: Bool

	@State private var title: String
	@State private var stepsText: String
	@State private var notes: String
	@State private var error: String?
	@State private var saving = false

	private var isCreate: Bool { workflow == nil }

	init(workflow: Workflow? = nil) {
		self.workflow = workflow
		_title = State(initialValue: workflow?.title ?? "")
		_stepsText = State(initialValue: "")
		_notes = State(initialValue: workflow?.notes ?? "")
	}

	var body: some View {
		ItemEditor(title: isCreate ? "Neuer Workflow" : "Workflow bearbeiten",
		           saveTitle: isCreate ? "Workflow anlegen" : "Workflow speichern",
		           saveIdentifier: "workflow.save", saving: saving, canSave: canSave,
		           hasChanges: hasChanges, error: error, save: save) {
			ItemField(title: "Titel") {
				TextField("Titel", text: $title, prompt: dsPrompt("z. B. Umzug vorbereiten"))
					.dsField()
					.focused($titleFocused)
			}
			if isCreate {
				ItemField(title: "Schritte") {
					VStack(alignment: .leading, spacing: DS.Space.sm) {
						textArea("Schritte", text: $stepsText)
						Text("Ein Schritt pro Zeile. Du kannst später weitere ergänzen.")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					}
				}
			} else {
				ItemField(title: "Notizen") {
					textArea("Notizen", text: $notes)
				}
			}
		}
		.defaultFocus($titleFocused, true)
	}

	private func textArea(_ label: String, text: Binding<String>) -> some View {
		TextEditor(text: text)
			.font(DS.Typo.rowTitle)
			// Gleicht den Innenabstand von TextEditor aus, damit der Text wie in den
			// einzeiligen Feldern beginnt.
			.padding(.horizontal, -5)
			.frame(height: 130)
			.dsField()
			// TextEditor meldet keine Textgrundlinie, die Beschriftung stünde sonst unten.
			.alignmentGuide(.firstTextBaseline) { $0[.top] + 20 }
			.accessibilityLabel(label)
	}

	// MARK: – Speichern

	private var canSave: Bool {
		!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	/// Weicht der Entwurf vom Ausgangsstand ab?
	private var hasChanges: Bool {
		guard let workflow else { return !title.isEmpty || !stepsText.isEmpty }
		return title != workflow.title || notes != workflow.notes
	}

	private func save() {
		guard canSave, !saving else { return }
		saving = true
		error = nil
		let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
		Task {
			let failure: String?
			if isCreate {
				// Schritte wie in der Web-App: einer pro Zeile, leerer Text raus.
				let steps = stepsText
					.split(separator: "\n", omittingEmptySubsequences: true)
					.map { $0.trimmingCharacters(in: .whitespaces) }
					.filter { !$0.isEmpty }
				failure = await store.createWorkflow(title: trimmed, steps: steps)
			} else {
				failure = await store.updateWorkflowEdit(
					workflow!, title: trimmed, notes: notes)
			}
			saving = false
			if let failure {
				error = failure
			} else {
				dismiss()
			}
		}
	}
}
