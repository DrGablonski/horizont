#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit
import HorizontKit

// MARK: – Live-Aktivität „Workflow" (Sperrbildschirm + Dynamic Island)

/// Farb-Helfer – bewusst eigener Name und `fileprivate`, damit keine Kollision
/// mit `extension Color { init(hex:) }` anderer Dateien im Ziel möglich ist.
fileprivate enum WorkflowLiveColor {
	/// sRGB-Hexwert (0xRRGGBB) in eine `Color` wandeln.
	static func hex(_ value: UInt64) -> Color {
		Color(.sRGB,
		      red: Double((value >> 16) & 0xFF) / 255.0,
		      green: Double((value >> 8) & 0xFF) / 255.0,
		      blue: Double(value & 0xFF) / 255.0,
		      opacity: 1.0)
	}

	/// Akzentfarbe aus dem Zustand (dunkle Variante).
	static func accent(_ state: WorkflowActivityState) -> Color { hex(state.accent) }

	/// Hintergrund der Aktivität (Entwurf „Fokus").
	static let background = hex(0x0A1329)
	/// Sekundärtext (Titel, Zähler, „Danach").
	static let muted = hex(0xB9C3D8)
	/// Haupttext (aktueller Schritt).
	static let text = hex(0xF4F6FB)
	/// Offenes Segment im Fortschrittsbalken.
	static let segmentOpen = hex(0x2C3767)
	/// Text auf dem Knopf (dunkel auf Akzent).
	static let buttonLabel = hex(0x291A16)
}

// MARK: – Einzelne Elemente

/// Kopfzeile: Akzentpunkt, Workflow-Titel, rechts „3 von 7".
fileprivate struct WorkflowLiveHeader: View {
	let state: WorkflowActivityState

	var body: some View {
		HStack(spacing: 6) {
			Circle()
				.fill(WorkflowLiveColor.accent(state))
				.frame(width: 6, height: 6)
			Text(state.title)
				.font(.system(size: 13, weight: .semibold))
				.foregroundStyle(WorkflowLiveColor.muted)
				.lineLimit(1)
			Spacer(minLength: 8)
			Text("\(state.position) von \(state.segments.count)")
				.font(.system(size: 13))
				.foregroundStyle(WorkflowLiveColor.muted)
		}
	}
}

/// Aktueller Schritt groß; erledigt: „Alle Schritte erledigt".
fileprivate struct WorkflowLiveStepTitle: View {
	let state: WorkflowActivityState

	var body: some View {
		Text(state.stepTitle)
			.font(.system(size: 20, weight: .bold))
			.foregroundStyle(WorkflowLiveColor.text)
			.lineLimit(1)
			.minimumScaleFactor(0.8)
			.frame(maxWidth: .infinity, alignment: .leading)
	}
}

/// Kleine Zeile unter dem Schritt: „Danach: …" oder Fehler-Hinweis.
fileprivate struct WorkflowLiveNextLine: View {
	let state: WorkflowActivityState

	var body: some View {
		Group {
			if let notice = state.notice {
				Text(notice)
					.font(.system(size: 13))
					.foregroundStyle(WorkflowLiveColor.muted)
					.lineLimit(1)
			} else if let nextTitle = state.nextTitle {
				Text("Danach: \(nextTitle)")
					.font(.system(size: 13))
					.foregroundStyle(WorkflowLiveColor.muted)
					.lineLimit(1)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

/// Segmentierter Fortschrittsbalken: je Schritt ein Segment.
/// Erledigt = Akzent, aktuell = Akzent mit Deckkraft 0.45, offen = gedämpftes Blau.
fileprivate struct WorkflowLiveSegmentsBar: View {
	let state: WorkflowActivityState

	var body: some View {
		HStack(spacing: 4) {
			ForEach(state.segments.indices, id: \.self) { index in
				RoundedRectangle(cornerRadius: 3, style: .continuous)
					.fill(fillColor(for: index))
					.frame(height: 6)
			}
		}
		.frame(maxWidth: .infinity)
	}

	private func fillColor(for index: Int) -> Color {
		if state.segments[index] { return WorkflowLiveColor.accent(state) }
		if index == state.currentIndex {
			return WorkflowLiveColor.accent(state).opacity(0.45)
		}
		return WorkflowLiveColor.segmentOpen
	}
}

/// Knopf über die volle Breite: Kapsel in Akzentfarbe, Haken + „Schritt erledigt".
fileprivate struct WorkflowLiveCompleteButton: View {
	let state: WorkflowActivityState
	let workflowId: String

	var body: some View {
		Button(intent: CompleteStepIntent(workflowId: workflowId,
										   stepId: state.stepId ?? "")) {
			HStack(spacing: 6) {
				Image(systemName: "checkmark")
					.font(.system(size: 14, weight: .semibold))
				Text("Schritt erledigt")
					.font(.system(size: 14, weight: .semibold))
			}
			.foregroundStyle(WorkflowLiveColor.buttonLabel)
			.frame(maxWidth: .infinity)
			.frame(height: 34)
		}
		.buttonStyle(.plain)
		.background(
			Capsule(style: .continuous)
				.fill(WorkflowLiveColor.accent(state))
		)
	}
}

/// Kleiner Fortschrittsring für die minimale Dynamic Island.
fileprivate struct WorkflowLiveProgressRing: View {
	let state: WorkflowActivityState

	private var fraction: Double {
		guard !state.segments.isEmpty else { return 0 }
		let done = state.segments.filter { $0 }.count
		return Double(done) / Double(state.segments.count)
	}

	var body: some View {
		ZStack {
			// Die Linie bleibt im Rahmen, sonst schneidet das System sie an.
			Circle()
				.strokeBorder(WorkflowLiveColor.segmentOpen, lineWidth: 3)
			Circle()
				.inset(by: 1.5)
				.trim(from: 0, to: fraction)
				.stroke(WorkflowLiveColor.accent(state),
						style: StrokeStyle(lineWidth: 3, lineCap: .round))
				.rotationEffect(.degrees(-90))
		}
		.frame(width: 22, height: 22)
	}
}

// MARK: – Inhalt für Sperrbildschirm und-expanded Dynamic Island

/// Gemeinsamer Inhalt für Sperrbildschirm und Dynamic Island (Zeilenabstand 6):
/// Schritt, „Danach"/Hinweis, Balken, Knopf.
fileprivate struct WorkflowLiveContent: View {
	let state: WorkflowActivityState
	let workflowId: String

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			WorkflowLiveStepTitle(state: state)
			WorkflowLiveNextLine(state: state)
			WorkflowLiveSegmentsBar(state: state)
			if !state.isFinished {
				if state.stepId != nil {
					WorkflowLiveCompleteButton(state: state, workflowId: workflowId)
				} else {
					// Höhe stabil halten, solange kein aktiver Schritt feststeht.
					Color.clear.frame(height: 34)
				}
			}
		}
	}
}

// MARK: – Widget

/// Live-Aktivität für einen Workflow: Sperrbildschirm („Fokus") und
/// Dynamic Island. Der Eintrag im WidgetBundle erfolgt separat.
struct WorkflowLiveActivity: Widget {
	var body: some WidgetConfiguration {
		ActivityConfiguration(for: WorkflowActivityAttributes.self) { context in
			// Sperrbildschirm / StandBy.
			WorkflowLiveLockScreenView(state: context.state,
									   workflowId: context.attributes.workflowId)
		} dynamicIsland: { context in
			DynamicIsland {
				// Expandierter Bereich.
				DynamicIslandExpandedRegion(.leading) {
					HStack(spacing: 6) {
						Circle()
							.fill(WorkflowLiveColor.accent(context.state))
							.frame(width: 6, height: 6)
						Text(context.state.title)
							.font(.system(size: 13, weight: .semibold))
							.foregroundStyle(WorkflowLiveColor.muted)
							.lineLimit(1)
					}
				}
				DynamicIslandExpandedRegion(.trailing) {
					Text("\(context.state.position) von \(context.state.segments.count)")
						.font(.system(size: 13))
						.foregroundStyle(WorkflowLiveColor.muted)
				}
				DynamicIslandExpandedRegion(.bottom) {
					WorkflowLiveContent(state: context.state,
										 workflowId: context.attributes.workflowId)
				}
			} compactLeading: {
				HStack(spacing: 5) {
					Circle()
						.fill(WorkflowLiveColor.accent(context.state))
						.frame(width: 6, height: 6)
					Text(context.state.stepTitle)
						.font(.system(size: 13, weight: .medium))
						.foregroundStyle(WorkflowLiveColor.muted)
						.lineLimit(1)
						.truncationMode(.tail)
						.frame(maxWidth: 80, alignment: .leading)
				}
			} compactTrailing: {
				Text("\(context.state.position)/\(context.state.segments.count)")
					.font(.system(size: 13, weight: .semibold))
					.foregroundStyle(WorkflowLiveColor.accent(context.state))
			} minimal: {
				WorkflowLiveProgressRing(state: context.state)
			}
		}
	}
}

/// Ansicht für den Sperrbildschirm: Kopfzeile + Inhalt, Innenabstand ca. 14/12.
fileprivate struct WorkflowLiveLockScreenView: View {
	let state: WorkflowActivityState
	let workflowId: String

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			WorkflowLiveHeader(state: state)
			WorkflowLiveContent(state: state, workflowId: workflowId)
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 12)
		.frame(maxWidth: .infinity, maxHeight: 160, alignment: .top)
		.dynamicTypeSize(...DynamicTypeSize.large)
		.activityBackgroundTint(WorkflowLiveColor.background)
	}
}
#endif