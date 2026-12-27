#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

public struct WorkflowDialog: View {
	private let workflow: Workflow?

	private let create: (String, [String]) async -> String?
	private let update: (Workflow, String, String) async -> String?
	@Environment(\.dismiss) private var dismiss
	@FocusState private var titleFocused: Bool

	@State private var title: String
	@State private var stepsText: String
	@State private var notes: String
	@State private var error: String?
	@State private var saving = false

	private var isCreate: Bool { workflow == nil }

	public init(workflow: Workflow? = nil,
	            create: @escaping (String, [String]) async -> String?,
	            update: @escaping (Workflow, String, String) async -> String?) {
		self.create = create
		self.update = update
		self.workflow = workflow
		_title = State(initialValue: workflow?.title ?? "")
		_stepsText = State(initialValue: "")
		_notes = State(initialValue: workflow?.notes ?? "")
	}

	public var body: some View {
		DialogEditor(title: isCreate ? "Neuer Workflow" : "Workflow bearbeiten",
		           saveTitle: isCreate ? "Workflow anlegen" : "Workflow speichern",
		           saveIdentifier: "workflow.save", saving: saving, canSave: canSave,
		           hasChanges: hasChanges, error: error, save: save) {
			DialogField("Titel") {
				TextField("Titel", text: $title, prompt: dsPrompt("z. B. Umzug vorbereiten"))
					.accessibilityLabel("Titel")
					.dsField()
					.focused($titleFocused)
			}
			if isCreate {
				DialogField("Schritte") {
					VStack(alignment: .leading, spacing: DS.Space.sm) {
						textArea("Schritte", text: $stepsText)
						Text("Ein Schritt pro Zeile. Du kannst später weitere ergänzen.")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					}
				}
			} else {
				DialogField("Notizen") {
					textArea("Notizen", text: $notes)
				}
			}
		}
		.defaultFocus($titleFocused, true)
	}

	private func textArea(_ label: String, text: Binding<String>) -> some View {
		TextField(label, text: text, axis: .vertical)
			.lineLimit(4...9)
			.dsField()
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
			if let workflow {
				failure = await update(workflow, trimmed, notes)
			} else {
				// Schritte wie in der Web-App: einer pro Zeile, leerer Text raus.
				let steps = stepsText
					.split(separator: "\n", omittingEmptySubsequences: true)
					.map { $0.trimmingCharacters(in: .whitespaces) }
					.filter { !$0.isEmpty }
				failure = await create(trimmed, steps)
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
#endif
