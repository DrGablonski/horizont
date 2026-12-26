import SwiftUI
import WidgetKit
import AppIntents
import HorizontKit

// MARK: – Auswahl-Intent

/// Konfigurations-Intent des Workflow-Widgets: welcher Workflow gezeigt wird.
struct WorkflowConfigurationIntent: WidgetConfigurationIntent {
	static var title: LocalizedStringResource = "Workflow"
	static var description = IntentDescription("Offenen Workflow aus Horizont anzeigen.")

	@Parameter(title: "Workflow")
	var workflow: WorkflowEntity?

	init() {}
}

// MARK: – Wählbare Workflows

/// Ein offener Workflow zur Auswahl im Widget.
struct WorkflowEntity: AppEntity, Identifiable, Equatable, Hashable {
	static var typeDisplayRepresentation: TypeDisplayRepresentation =
		TypeDisplayRepresentation(name: "Workflow")
	static var defaultQuery = WorkflowEntityQuery()

	var id: String
	var title: String

	var displayRepresentation: DisplayRepresentation {
		DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title))
	}
}

/// Liefert die offenen Workflows aus dem Snapshot (App Group).
struct WorkflowEntityQuery: EntityQuery {
	func entities(for identifiers: [String]) async throws -> [WorkflowEntity] {
		let workflows = HorizontSnapshot.load()?.workflows ?? []
		return workflows
			.filter { identifiers.contains($0.id) }
			.map { WorkflowEntity(id: $0.id, title: $0.title) }
	}

	func suggestedEntities() async throws -> [WorkflowEntity] {
		(HorizontSnapshot.load()?.workflows ?? [])
			.map { WorkflowEntity(id: $0.id, title: $0.title) }
	}
}

// MARK: – Timeline-Eintrag

/// Entry des Workflow-Widgets: Snapshot plus gewählte Workflow-ID (nil = erster
/// offener Workflow).
struct WorkflowEntry: WidgetKit.TimelineEntry {
	let date: Date
	let snapshot: WidgetSnapshot?
	let workflowId: String?

	var todayKey: String { WidgetSnapshot.dayKey(for: date) }

	/// Der angezeigte Workflow: gewählte ID, sonst der erste offene.
	var workflow: WidgetSnapshot.Flow? {
		guard let snapshot else { return nil }
		if let workflowId {
			// Konfigurierter, aber nicht (mehr) offener Workflow: nichts raten.
			return snapshot.workflows.first { $0.id == workflowId }
		}
		return snapshot.workflows.first
	}

	var accent: WidgetSnapshot.Accent { snapshot?.accent ?? WidgetSnapshot.empty.accent }
}

// MARK: – Provider

struct WorkflowProvider: AppIntentTimelineProvider {
	typealias Intent = WorkflowConfigurationIntent
	func placeholder(in context: Context) -> WorkflowEntry {
		WorkflowEntry(date: Date(), snapshot: .sample, workflowId: nil)
	}

	func snapshot(for intent: WorkflowConfigurationIntent,
				  in context: Context) async -> WorkflowEntry {
		WorkflowEntry(date: Date(),
					  snapshot: HorizontSnapshot.load() ?? (context.isPreview ? .sample : nil),
					  workflowId: intent.workflow?.id)
	}

	func timeline(for intent: WorkflowConfigurationIntent,
				  in context: Context) async -> Timeline<WorkflowEntry> {
		let jetzt = Date()
		let snapshot = HorizontSnapshot.load()
		let id = intent.workflow?.id
		let einträge = HorizontZeit.zeitpunkte(fuer: jetzt, snapshot: snapshot)
			.map { WorkflowEntry(date: $0, snapshot: snapshot, workflowId: id) }
		return Timeline(entries: einträge,
		                policy: .after(HorizontZeit.naechsteMitternacht(after: jetzt)))
	}
}

// MARK: – Ansicht

/// Fortschritt „3 von 7" – der nächste zu erledigende Schritt zählt mit.
private func workflowPosition(_ flow: WidgetSnapshot.Flow) -> Int {
	min(flow.doneSteps + 1, max(flow.totalSteps, 1))
}

private func workflowFortschritt(_ flow: WidgetSnapshot.Flow) -> Double {
	guard flow.totalSteps > 0 else { return 0 }
	return min(Double(flow.doneSteps) / Double(flow.totalSteps), 1)
}

struct WorkflowWidgetView: View {
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme

	let entry: WorkflowEntry

	private var farben: WidgetFarben {
		WidgetFarben(accent: entry.accent, scheme: scheme)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.sm) {
			if let flow = entry.workflow {
				WidgetKopf(title: flow.title,
						   unterzeile: "Workflow",
						   farben: farben)
				inhalt(flow)
				Spacer(minLength: 0)
				if let notice = entry.snapshot?.notice {
					WidgetHinweis(text: notice, farben: farben)
				}
			} else if entry.snapshot == nil {
				KeinSnapshotView(farben: farben)
			} else {
				KeinWorkflowView(farben: farben)
			}
		}
		.containerBackground(for: .widget) { WidgetHintergrund(accent: entry.accent) }
	}

	@ViewBuilder
	private func inhalt(_ flow: WidgetSnapshot.Flow) -> some View {
		VStack(alignment: .leading, spacing: WSRaster.xs + 2) {
			HStack(spacing: WSRaster.sm) {
				Text("\(workflowPosition(flow)) von \(flow.totalSteps)")
					.font(.system(size: 13, weight: .semibold).monospacedDigit())
					.foregroundStyle(farben.textPrimary)
				Spacer(minLength: 0)
			}
			fortschrittsbalken(flow)
			if let step = flow.activeStepTitle {
				Text(step)
					.font(.system(size: 12))
					.foregroundStyle(farben.textSecondary)
					.lineLimit(family == .systemLarge ? 2 : 1)
			}
			if let stepId = flow.activeStepId {
				Button(intent: CompleteStepIntent(workflowId: flow.id, stepId: stepId)) {
					Text("Erledigt")
						.font(.system(size: 11, weight: .semibold))
						.foregroundStyle(farben.surface)
						.padding(.horizontal, WSRaster.sm)
						.padding(.vertical, WSRaster.xxs + 1)
						.background(farben.accent, in: Capsule())
				}
				.buttonStyle(.plain)
			}
		}
	}

	private func fortschrittsbalken(_ flow: WidgetSnapshot.Flow) -> some View {
		GeometryReader { geo in
			ZStack(alignment: .leading) {
				Capsule()
					.fill(farben.fillSubtle)
					.frame(height: 5)
				Capsule()
					.fill(farben.accent)
					.frame(width: geo.size.width * workflowFortschritt(flow), height: 5)
			}
		}
		.frame(height: 5)
	}
}

/// Kein offener Workflow (alle erledigt oder noch keiner vorhanden).
struct KeinWorkflowView: View {
	let farben: WidgetFarben

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.xs) {
			Image(systemName: "checkmark.seal")
				.font(.system(size: 20, weight: .light))
				.foregroundStyle(farben.success)
			Text("Kein offener Workflow")
				.font(.system(size: 12, weight: .medium))
				.foregroundStyle(farben.textPrimary)
			Spacer(minLength: 0)
		}
	}
}

struct WorkflowWidget: Widget {
	static let kind = "de.hott.horizont.workflow"

	var body: some WidgetConfiguration {
		AppIntentConfiguration(kind: Self.kind,
							   intent: WorkflowConfigurationIntent.self,
							   provider: WorkflowProvider()) { entry in
			WorkflowWidgetView(entry: entry)
		}
		.configurationDisplayName("Workflow")
		.description("Fortschritt eines offenen Workflows in Horizont.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
	}
}

// MARK: – Workflow (Sperrbildschirm, Accessory circular – nur iOS)

#if os(iOS)
struct WorkflowAccessoryView: View {
	@Environment(\.colorScheme) private var scheme

	let entry: WorkflowEntry

	var body: some View {
		let flow = entry.workflow
		let accent = WidgetFarben(accent: entry.accent, scheme: scheme).accent
		let fortschritt = flow.map(workflowFortschritt) ?? 0
		ZStack {
			// Die Linie bleibt im Rahmen, sonst schneidet das System sie an.
			Circle()
				.strokeBorder(Color.primary.opacity(0.25), lineWidth: 3)
			Circle()
				.inset(by: 1.5)
				.trim(from: 0, to: fortschritt)
				.stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
				.rotationEffect(.degrees(-90))
			if let flow {
				Text("\(flow.doneSteps)/\(flow.totalSteps)")
					.font(.system(size: 13, weight: .semibold).monospacedDigit())
					.foregroundStyle(.primary)
			} else {
				Image(systemName: "checkmark")
					.font(.system(size: 14, weight: .semibold))
					.foregroundStyle(.secondary)
			}
		}
		.accessibilityLabel(flow.map { "\($0.title): \($0.doneSteps) von \($0.totalSteps)" }
			?? "Kein offener Workflow")
		.containerBackground(for: .widget) { Color.clear }
	}
}

struct WorkflowAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.workflow.accessory"

	var body: some WidgetConfiguration {
		AppIntentConfiguration(kind: Self.kind,
							   intent: WorkflowConfigurationIntent.self,
							   provider: WorkflowProvider()) { entry in
			WorkflowAccessoryView(entry: entry)
		}
		.configurationDisplayName("Workflow (Fortschritt)")
		.description("Fortschrittsring eines offenen Workflows.")
		.supportedFamilies([.accessoryCircular])
	}
}
#endif