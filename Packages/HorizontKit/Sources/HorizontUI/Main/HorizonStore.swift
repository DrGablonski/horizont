#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Datenstand, den die Hauptansichten von iPhone und iPad brauchen. Die
/// `AppStore`-Klassen beider Apps erfüllen das.
@MainActor
public protocol HorizonStore: EntryStore {
	/// Steigt nach jeder Änderung an Einträgen; Monate und Suche laden dann neu.
	var revision: Int { get }
	var homeError: String? { get }
	var homeBusy: Bool { get }
	var offline: Bool { get }
	var lastSync: Date? { get }
	var calendarsLoaded: Bool { get }
	var calendarsError: String? { get }
	var workflows: [Workflow] { get }
	var workflowsError: String? { get }
	var workflowsBusy: Bool { get }
	/// Zuletzt angelegter Workflow, er wird nach dem Anlegen gezeigt.
	var createdWorkflowID: String? { get }
	/// Zuletzt abgehakte Aufgabe, solange sie sich wieder öffnen lässt.
	var lastCompleted: EventItem? { get }
	/// Fehler einer Aktion, die keine eigene Stelle für die Meldung hat.
	var actionError: String? { get set }

	func prefetchIfNeeded() async
	func refresh() async
	func loadHome() async
	func calendarMonth(_ month: String) async throws -> ArchiveMonth
	func search(_ term: String) async throws -> CalendarResults
	func undo()
	func dismissUndo()

	func loadWorkflows() async
	func workflow(_ id: String) -> Workflow?
	func toggleStep(workflowId: String, stepId: String) async
	func resetWorkflow(_ id: String) async
	func deleteWorkflow(_ id: String) async
	func addStep(workflowId: String, title: String) async -> String?
	func renameStep(workflowId: String, stepId: String, title: String) async -> String?
	func deleteStep(workflowId: String, stepId: String) async -> String?
}

/// Blätter, die jede App selbst beisteuert.
public struct HorizonScreens {
	/// Einstellungen samt Schließen-Möglichkeit.
	let settings: () -> AnyView
	/// Ohne Workflow entsteht ein neuer.
	let workflowEditor: (Workflow?) -> AnyView

	public init<Settings: View, Editor: View>(
		@ViewBuilder settings: @escaping () -> Settings,
		@ViewBuilder workflowEditor: @escaping (Workflow?) -> Editor
	) {
		self.settings = { AnyView(settings()) }
		self.workflowEditor = { AnyView(workflowEditor($0)) }
	}
}
#endif
