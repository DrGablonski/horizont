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

	/// Der angezeigte Workflow: gewählte ID, sonst der erste offene.
	var workflow: WidgetSnapshot.Flow? {
		guard let snapshot else { return nil }
		if let workflowId {
			// Konfigurierter, aber nicht (mehr) offener Workflow: nichts raten.
			return snapshot.workflows.first { $0.id == workflowId }
		}
		return snapshot.workflows.first
	}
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

// MARK: – Workflow und Live-Aktivität

/// Ring und Zähler beziehen sich immer auf die erledigten Schritte. Die
/// Position des aktiven Schritts kann bei freier Reihenfolge davon abweichen.
struct WorkflowRing: View {
	let erledigt: Int
	let gesamt: Int
	let akzent: Color
	private let linie: CGFloat = 3

	var body: some View {
		let anteil = gesamt > 0 ? min(Double(erledigt) / Double(gesamt), 1) : 0
		ZStack {
			Circle().strokeBorder(akzent.opacity(0.25), lineWidth: linie)
			if anteil > 0 {
				Circle()
					.inset(by: linie / 2)
					.trim(from: 0, to: anteil)
					.stroke(akzent, style: StrokeStyle(lineWidth: linie, lineCap: .round))
					.rotationEffect(.degrees(-90))
					.widgetAccentable()
			}
		}
		.accessibilityLabel("\(erledigt) von \(gesamt) erledigt")
	}
}

struct WorkflowBalken: View {
	let erledigt: Int
	let gesamt: Int
	let farben: WidgetFarben
	/// Nur die Live-Aktivität kennt die Reihenfolge der einzelnen Schritte.
	var zustand: WorkflowActivityState? = nil

	var body: some View {
		let schiene = farben.sekundär.opacity(0.25)
		if gesamt > 0 {
			GeometryReader { geo in
				if CGFloat(gesamt) * 7 <= geo.size.width {
					HStack(spacing: 3) {
						ForEach(0..<gesamt, id: \.self) { i in
							let fertig = zustand?.segments[i] ?? (i < erledigt)
							let aktiv = zustand?.currentIndex == i
							Capsule()
								.fill(fertig ? farben.akzent : (aktiv ? farben.akzent.opacity(0.55) : schiene))
								.widgetAccentable(fertig || aktiv)
						}
					}
				} else {
					// Bei vielen Schritten würden die Lücken den Platz aufbrauchen.
					Capsule().fill(schiene)
					Capsule().fill(farben.akzent)
						.frame(width: geo.size.width * min(1, CGFloat(erledigt) / CGFloat(gesamt)))
						.widgetAccentable()
				}
			}
			.frame(height: 5)
			.accessibilityHidden(true)
		}
	}
}

struct WorkflowSchritt: View {
	let workflowId: String
	let stepId: String?
	let titel: String
	let farben: WidgetFarben
	var größe: CGFloat = 15
	var zeilen = 2
	var fertig = false

	var body: some View {
		HStack(spacing: 4) {
			if let stepId, !fertig {
				Button(intent: CompleteStepIntent(workflowId: workflowId, stepId: stepId)) {
					Image(systemName: "circle")
						.font(.system(size: größe + 4))
						.foregroundStyle(farben.akzent)
						.frame(width: größe + 16, height: größe + 16)
						.contentShape(Rectangle())
						.widgetAccentable()
				}
				.buttonStyle(.plain)
				.accessibilityLabel("Schritt abhaken: \(titel)")
				.padding(.leading, -6)
			} else if fertig {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(farben.akzent)
					.widgetAccentable()
			}
			Text(titel)
				.font(WidgetSchrift.überschrift(größe))
				.foregroundStyle(farben.text)
				.lineLimit(zeilen)
				.minimumScaleFactor(0.8)
				.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

struct WorkflowWidgetView: View {
	@Environment(\.widgetFamily) private var family
	let entry: WorkflowEntry

	var body: some View {
		let groß = family == .systemLarge
		let klein = family == .systemSmall
		let flow = entry.workflow
		let fortschritt = klein ? nil : flow.map { "\($0.doneSteps) von \($0.totalSteps) erledigt" }
		WidgetSeite(snapshot: entry.snapshot, titel: flow?.title ?? "Workflow.", zusatz: fortschritt) { farben in
			if let flow {
				HStack(spacing: 8) {
					if klein {
						Text("\(flow.doneSteps)/\(flow.totalSteps)")
							.font(.custom("Georgia-Italic", fixedSize: 14))
							.foregroundStyle(farben.akzent)
							.lineLimit(1)
							.widgetAccentable()
							.layoutPriority(1)
					}
					WorkflowBalken(erledigt: flow.doneSteps, gesamt: flow.totalSteps, farben: farben)
				}
				if groß && flow.activeStepId != nil {
					Text("Als Nächstes")
						.font(.system(size: 13, weight: .medium))
						.foregroundStyle(farben.akzent)
				}
				WorkflowSchritt(workflowId: flow.id, stepId: flow.activeStepId,
				                titel: flow.activeStepTitle ?? (flow.totalSteps == 0 ? "Noch keine Schritte" : "Wird aktualisiert …"),
				                farben: farben, größe: groß ? 18 : (klein ? 13 : 16),
				                zeilen: groß ? 3 : 2)
				if groß, let andere = entry.snapshot?.workflows.filter({ $0.id != flow.id }), !andere.isEmpty {
					weitere(andere, farben: farben)
				}
			} else {
				WidgetLeer(text: "Kein offener Workflow", symbol: "checkmark.circle", farben: farben)
			}
		}
	}

	private func weitere(_ flows: [WidgetSnapshot.Flow], farben: WidgetFarben) -> some View {
		GeometryReader { geo in
			let anzahl = Int(geo.size.height / 26) - 1
			if anzahl > 0 {
				VStack(alignment: .leading, spacing: 0) {
					Text("Weitere Workflows")
						.font(WidgetSchrift.überschrift(14))
						.foregroundStyle(farben.sekundär)
						.frame(height: 26)
					ForEach(flows.prefix(anzahl)) { flow in
						HStack {
							Text(flow.title)
								.foregroundStyle(farben.text)
								.frame(maxWidth: .infinity, alignment: .leading)
							Text("\(flow.doneSteps)/\(flow.totalSteps)")
								.foregroundStyle(farben.sekundär)
								.monospacedDigit()
								.layoutPriority(1)
						}
						.font(.system(size: 14))
						.lineLimit(1)
						.frame(height: 26)
					}
				}
			}
		}
	}
}

struct WorkflowWidget: Widget {
	static let kind = "de.hott.horizont.workflow"

	var body: some WidgetConfiguration {
		AppIntentConfiguration(kind: Self.kind, intent: WorkflowConfigurationIntent.self,
		                       provider: WorkflowProvider()) { entry in
			WorkflowWidgetView(entry: entry)
		}
		.configurationDisplayName("Workflow")
		.description("Fortschritt und nächster Schritt eines offenen Workflows.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
		.contentMarginsDisabled()
	}
}

#if os(iOS)
struct WorkflowAccessoryView: View {
	@Environment(\.widgetFamily) private var family
	let entry: WorkflowEntry

	var body: some View {
		let leer = entry.snapshot == nil ? "In Horizont anmelden" : "Kein offener Workflow"
		Group {
			if let flow = entry.workflow {
				let stand = "\(flow.doneSteps)/\(flow.totalSteps)"
				switch family {
				case .accessoryInline:
					Label("\(stand) · \(flow.activeStepTitle ?? flow.title)", systemImage: "checklist")
				case .accessoryCircular:
					WorkflowRing(erledigt: flow.doneSteps, gesamt: flow.totalSteps, akzent: .primary)
						.overlay {
							Text(stand)
								.font(.system(size: 14, weight: .bold).monospacedDigit())
								.lineLimit(1)
								.minimumScaleFactor(0.55)
								.padding(.horizontal, 6)
						}
						.accessibilityElement(children: .ignore)
						.accessibilityLabel("\(flow.title), \(flow.doneSteps) von \(flow.totalSteps) erledigt")
				default:
					VStack(alignment: .leading, spacing: 3) {
						HStack {
							Text(flow.title).fontWeight(.bold)
							Spacer(minLength: 0)
							Text(stand).layoutPriority(1).widgetAccentable()
						}
						.font(.system(size: 13))
						.lineLimit(1)
						if let notice = entry.snapshot?.notice {
							WidgetHinweis(text: notice, farben: .sperrbildschirm)
						} else if let schritt = flow.activeStepTitle {
							WorkflowSchritt(workflowId: flow.id, stepId: flow.activeStepId, titel: schritt,
							                farben: .sperrbildschirm, größe: 13)
						} else {
							WorkflowBalken(erledigt: flow.doneSteps, gesamt: flow.totalSteps, farben: .sperrbildschirm)
						}
					}
				}
			} else if family == .accessoryCircular {
				Image(systemName: entry.snapshot == nil ? "person.crop.circle" : "checkmark")
					.accessibilityLabel(leer)
			} else {
				Text(leer)
			}
		}
		.containerBackground(for: .widget) { Color.clear }
	}
}

struct WorkflowAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.workflow.accessory"

	var body: some WidgetConfiguration {
		AppIntentConfiguration(kind: Self.kind, intent: WorkflowConfigurationIntent.self,
		                       provider: WorkflowProvider()) { entry in
			WorkflowAccessoryView(entry: entry)
		}
		.configurationDisplayName("Workflow (kompakt)")
		.description("Fortschritt und nächster Schritt auf dem Sperrbildschirm.")
		.supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
	}
}
#endif
