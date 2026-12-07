import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif

// MARK: – Live-Aktivität für Workflows (iPhone/iPad, iOS 17)

/// Zustand der Workflow-Live-Aktivität – nur Foundation, damit die Datei auch
/// unter Linux (`swift test`) baut. Wird als `ContentState` der Aktivität
/// über die App Group mitgeliefert; die UI liegt in
/// `widgets/Sources/WorkflowLiveActivity.swift`.
public struct WorkflowActivityState: Codable, Hashable {
	/// Workflow-Titel.
	public var title: String
	/// ID des aktuellen (nächsten zu erledigenden) Schritts; nil = alles erledigt.
	public var stepId: String?
	/// Titel des aktuellen Schritts; bei fertigem Workflow „Alle Schritte erledigt".
	public var stepTitle: String
	/// Titel des nächsten offenen Schritts nach dem aktuellen; nil = keiner.
	public var nextTitle: String?
	/// Je Schritt: true = erledigt (für den segmentierten Fortschrittsbalken).
	public var segments: [Bool]
	/// Index des aktuellen Schritts in `segments`; == `segments.count` wenn fertig.
	public var currentIndex: Int
	/// Akzentfarbe als sRGB-Hexwert (dunkle Variante), z. B. 0xF0A65A.
	public var accent: UInt64
	/// Fehlerhinweis (z. B. nach fehlgeschlagener Widget-Aktion); nil = keiner.
	public var notice: String?

	/// Zustand aus einem Workflow berechnen.
	///
	/// Aktueller Schritt ist `activeStepId`, sonst der erste offene Schritt.
	/// `nextTitle` ist der nächste offene Schritt danach – gibt es keinen, greift
	/// der früheste offene Schritt davor. Ist alles erledigt, gilt der Endzustand.
	public init(workflow: Workflow, accent: UInt64) {
		let segments = workflow.steps.map(\.done)
		let openIndices = workflow.steps.indices.filter { !workflow.steps[$0].done }
		self.accent = accent
		self.notice = nil
		self.segments = segments
		self.title = workflow.title

		guard let firstOpen = openIndices.first else {
			// Alles erledigt (oder keine Schritte) – Endzustand.
			self.stepId = nil
			self.stepTitle = "Alle Schritte erledigt"
			self.nextTitle = nil
			self.currentIndex = segments.count
			return
		}

		let currentIndex: Int
		if let activeStepId = workflow.activeStepId,
		   let activeIndex = workflow.steps.firstIndex(where: { $0.id == activeStepId }),
		   !workflow.steps[activeIndex].done {
			currentIndex = activeIndex
		} else {
			currentIndex = firstOpen
		}
		let nextIndex = openIndices.first(where: { $0 > currentIndex })
			?? openIndices.first(where: { $0 < currentIndex })

		self.stepId = workflow.steps[currentIndex].id
		self.stepTitle = workflow.steps[currentIndex].title
		self.nextTitle = nextIndex.map { workflow.steps[$0].title }
		self.currentIndex = currentIndex
	}

	/// true, wenn alle Schritte erledigt sind.
	public var isFinished: Bool { currentIndex >= segments.count }

	/// 1-basierte Position im Workflow, höchstens `segments.count`.
	public var position: Int { min(max(currentIndex + 1, 1), segments.count) }

	/// Optimistischer Zustand direkt nach „Schritt erledigt" (vor der
	/// Server-Antwort): aktueller Schritt als erledigt, der nächste offene
	/// rückt nach. Dessen ID kennt der Zustand nicht – `stepId` bleibt nil,
	/// der Knopf ist bis zur Server-Antwort ausgeblendet (kein Doppel-Tippen).
	/// Gehört `stepId` nicht zum aktuellen Schritt, bleibt alles unverändert.
	public func completing(stepId: String) -> WorkflowActivityState {
		guard self.stepId == stepId, segments.indices.contains(currentIndex) else { return self }
		var next = self
		next.notice = nil
		next.segments[currentIndex] = true
		let following = next.segments.indices.first { $0 > currentIndex && !next.segments[$0] }
			?? next.segments.indices.first { !next.segments[$0] }
		next.stepId = nil
		next.nextTitle = nil
		if let following {
			next.currentIndex = following
			next.stepTitle = nextTitle ?? stepTitle
		} else {
			next.currentIndex = next.segments.count
			next.stepTitle = "Alle Schritte erledigt"
		}
		return next
	}
}

#if os(iOS) && canImport(ActivityKit)
/// Attributes der Workflow-Live-Aktivität – keine Push-Updates, nur die
/// Workflow-ID zur Zuordnung laufender Aktivitäten.
public struct WorkflowActivityAttributes: ActivityAttributes {
	public typealias ContentState = WorkflowActivityState
	public var workflowId: String
	public init(workflowId: String) {
		self.workflowId = workflowId
	}
}
#endif

/// Steuern der Workflow-Live-Aktivität. Auf allen Plattformen vorhanden –
/// außerhalb von iOS (bzw. ohne ActivityKit) tun die Methoden nichts.
public enum WorkflowActivityController {
	#if os(iOS) && canImport(ActivityKit)

	/// Aktuell laufende Aktivitäten (Kopie für die Iteration).
	private static var runningActivities: [Activity<WorkflowActivityAttributes>] {
		Activity<WorkflowActivityAttributes>.activities
	}

	/// true, wenn Live-Aktivitäten auf dem Gerät erlaubt sind.
	public static var isSupported: Bool {
		ActivityAuthorizationInfo().areActivitiesEnabled
	}

	/// ID des Workflows, dessen Live-Aktivität gerade läuft; nil = keine.
	public static func runningWorkflowId() -> String? {
		runningActivities.first?.attributes.workflowId
	}

	/// Live-Aktivität für den Workflow starten. Beendet vorher alle anderen
	/// laufenden Aktivitäten. Rückgabe: deutscher Fehlertext oder nil bei Erfolg.
	public static func start(_ workflow: Workflow, accent: UInt64) async -> String? {
		guard isSupported else {
			return "Live-Aktivitäten sind in den Einstellungen deaktiviert."
		}
		let state = WorkflowActivityState(workflow: workflow, accent: accent)
		guard !state.isFinished else {
			return "Der Workflow ist bereits erledigt."
		}
		await endAll()
		do {
			_ = try Activity.request(
				attributes: WorkflowActivityAttributes(workflowId: workflow.id),
				content: ActivityContent(state: state, staleDate: nil),
				pushType: nil)
			return nil
		} catch {
			return "Live-Aktivität konnte nicht gestartet werden: \(error.localizedDescription)"
		}
	}

	/// Alle laufenden Aktivitäten mit den aktuellen Workflow-Daten synchronisieren.
	/// Workflow nicht mehr vorhanden → sofort beenden; Workflow erledigt → mit
	/// Endzustand beenden (nach ca. 1 Minute ausgeblendet).
	public static func sync(workflows: [Workflow]) async {
		let byId = Dictionary(workflows.map { ($0.id, $0) },
		                      uniquingKeysWith: { $1 })
		for activity in runningActivities {
			guard let workflow = byId[activity.attributes.workflowId] else {
				await activity.end(nil, dismissalPolicy: .immediate)
				continue
			}
			await apply(workflow, to: activity)
		}
	}

	/// Einzelne laufende Aktivität aktualisieren – nur wenn sie zu diesem
	/// Workflow gehört (siehe `sync(workflows:)` für die Massenpflege).
	public static func sync(workflow: Workflow) async {
		for activity in runningActivities
		where activity.attributes.workflowId == workflow.id {
			await apply(workflow, to: activity)
		}
	}

	/// Sofortiges Feedback nach „Schritt erledigt": Aktivität optimistisch
	/// weiterrücken (siehe `WorkflowActivityState.completing`). Rückgabe: der
	/// vorherige Zustand für einen Rollback; nil = keine passende Aktivität.
	public static func beginCompleting(workflowId: String, stepId: String) async -> WorkflowActivityState? {
		var previous: WorkflowActivityState?
		for activity in runningActivities
		where activity.attributes.workflowId == workflowId {
			let state = activity.content.state
			let next = state.completing(stepId: stepId)
			guard next != state else { continue }
			previous = state
			await activity.update(ActivityContent(state: next, staleDate: nil))
		}
		return previous
	}

	/// Fehlerhinweis in der laufenden Aktivität des Workflows anzeigen;
	/// `restoring` setzt vorher einen optimistischen Zustand zurück.
	public static func fail(workflowId: String, message: String,
	                        restoring previous: WorkflowActivityState? = nil) async {
		for activity in runningActivities
		where activity.attributes.workflowId == workflowId {
			var state = previous ?? activity.content.state
			state.notice = message
			await activity.update(ActivityContent(state: state, staleDate: nil))
		}
	}

	/// Alle laufenden Aktivitäten sofort beenden.
	public static func endAll() async {
		for activity in runningActivities {
			await activity.end(nil, dismissalPolicy: .immediate)
		}
	}

	/// Laufende Aktivität mit neuem Zustand Versorgung; Akzentfarbe bleibt die
	/// der laufenden Aktivität erhalten, `notice` wird gelöscht. Erledigter
	/// Workflow: Endzustand zeigen und nach ca. 1 Minute ausblenden.
	private static func apply(
		_ workflow: Workflow,
		to activity: Activity<WorkflowActivityAttributes>
	) async {
		var state = WorkflowActivityState(workflow: workflow,
		                                  accent: activity.content.state.accent)
		state.notice = nil
		if state.isFinished {
			await activity.end(ActivityContent(state: state, staleDate: nil),
			                   dismissalPolicy: .after(Date().addingTimeInterval(60)))
		} else {
			await activity.update(ActivityContent(state: state, staleDate: nil))
		}
	}

	#else

	/// außerhalb von iOS: immer false.
	public static var isSupported: Bool { false }

	public static func runningWorkflowId() -> String? { nil }

	public static func start(_ workflow: Workflow, accent: UInt64) async -> String? { nil }

	public static func sync(workflows: [Workflow]) async {}

	public static func sync(workflow: Workflow) async {}

	public static func beginCompleting(workflowId: String, stepId: String) async -> WorkflowActivityState? { nil }

	public static func fail(workflowId: String, message: String,
	                        restoring previous: WorkflowActivityState? = nil) async {}

	public static func endAll() async {}

	#endif
}