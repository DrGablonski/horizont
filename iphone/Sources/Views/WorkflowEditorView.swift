import HorizontKit
import SwiftUI

/// Blatt „Neuer Workflow“ bzw. „Workflow bearbeiten“ aus HorizontUI.
struct WorkflowEditingSheet: View {
	@Environment(AppStore.self) private var store
	var workflow: Workflow? = nil

	var body: some View {
		WorkflowDialog(workflow: workflow, create: { title, steps in
			await store.createWorkflow(title: title, steps: steps)
		}, update: { workflow, title, notes in
			await store.updateWorkflowEdit(workflow, title: title, notes: notes)
		})
	}
}
