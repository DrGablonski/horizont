#if canImport(AppIntents)
import AppIntents
import Foundation
#if os(iOS)
import ActivityKit
#endif
import HorizontKit

// MARK: – App Intent „Schritt erledigen" (Widget und iOS-App)

// Unter iOS ist der Intent ein `LiveActivityIntent`: Dann führt das System
// `perform()` im App-Prozess aus. Dafür muss die Datei (`widgets/Shared`) in
// App und Widget-Extension kompiliert werden. macOS kennt nur `AppIntent`.
#if os(iOS)
typealias StepIntentProtocol = LiveActivityIntent
#else
typealias StepIntentProtocol = AppIntent
#endif

/// Markiert einen Workflow-Schritt als erledigt – nutzt denselben Pfad
/// (`WidgetBridge.completeStep`) wie die Bestands-Widgets.
struct CompleteStepIntent: StepIntentProtocol {
	static var title: LocalizedStringResource = "Schritt erledigen"
	static var description = IntentDescription("Markiert einen Schritt als erledigt.")

	@Parameter(title: "Workflow")
	var workflowId: String

	@Parameter(title: "Schritt")
	var stepId: String

	init() {}

	init(workflowId: String, stepId: String) {
		self.workflowId = workflowId
		self.stepId = stepId
	}

	func perform() async throws -> some IntentResult {
		await WidgetBridge.completeStep(groupID: AppGroup.id,
										workflowId: workflowId,
										stepId: stepId)
		return .result()
	}
}
#endif