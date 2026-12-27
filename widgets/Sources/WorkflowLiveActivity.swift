#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit
import HorizontKit

private extension WorkflowActivityState {
	var erledigt: Int { segments.filter { $0 }.count }
	var anzeige: String { "\(erledigt) von \(segments.count) erledigt" }
}

/// Sperrbildschirm und ausgeklappte Dynamic Island nutzen dieselbe
/// Schrittzeile. Während des Speicherns fehlt die ID und damit der Knopf.
private struct WorkflowLiveInhalt: View {
	let state: WorkflowActivityState
	let workflowId: String
	let farben: WidgetFarben

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			WorkflowBalken(erledigt: state.erledigt, gesamt: state.segments.count,
			               farben: farben, zustand: state)
			WorkflowSchritt(workflowId: workflowId, stepId: state.stepId, titel: state.stepTitle,
			                farben: farben, größe: 18, fertig: state.isFinished)
			if let notice = state.notice {
				WidgetHinweis(text: notice, farben: farben)
			} else if let danach = state.nextTitle {
				Text("Danach: \(danach)")
					.font(.system(size: 13))
					.foregroundStyle(farben.sekundär)
					.lineLimit(1)
			}
		}
	}
}

private struct WorkflowLiveSperrbildschirm: View {
	@Environment(\.colorScheme) private var scheme
	@Environment(\.widgetRenderingMode) private var mode
	let state: WorkflowActivityState
	let workflowId: String

	var body: some View {
		let farben = WidgetFarben(scheme: scheme, monochrom: mode != .fullColor)
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Text(state.title)
					.font(WidgetSchrift.überschrift(16))
					.foregroundStyle(farben.text)
				Text(state.anzeige)
					.font(.custom("Georgia-Italic", fixedSize: 14))
					.foregroundStyle(farben.akzent)
					.layoutPriority(1)
					.widgetAccentable()
			}
			.lineLimit(1)
			.minimumScaleFactor(0.8)
			WorkflowLiveInhalt(state: state, workflowId: workflowId, farben: farben)
		}
		.padding(.horizontal, 16)
		.padding(.top, farben.monochrom ? 14 : 32)
		.padding(.bottom, 14)
		.background { WidgetHintergrund(farben: farben, höhe: 32) }
		.activityBackgroundTint(farben.monochrom ? nil : farben.hintergrund)
	}
}

struct WorkflowLiveActivity: Widget {
	var body: some WidgetConfiguration {
		ActivityConfiguration(for: WorkflowActivityAttributes.self) { context in
			WorkflowLiveSperrbildschirm(state: context.state, workflowId: context.attributes.workflowId)
		} dynamicIsland: { context in
			let state = context.state
			let farben = WidgetFarben(scheme: .dark)
			return DynamicIsland {
				DynamicIslandExpandedRegion(.leading) {
					Text(state.title)
						.font(WidgetSchrift.überschrift(14))
						.foregroundStyle(farben.text)
						.lineLimit(1)
						.dynamicIsland(verticalPlacement: .belowIfTooWide)
				}
				DynamicIslandExpandedRegion(.trailing) {
					Text(state.anzeige)
						.font(.custom("Georgia-Italic", fixedSize: 13))
						.foregroundStyle(farben.akzent)
						.lineLimit(1)
						.minimumScaleFactor(0.8)
						.dynamicIsland(verticalPlacement: .belowIfTooWide)
				}
				DynamicIslandExpandedRegion(.bottom) {
					WorkflowLiveInhalt(state: state, workflowId: context.attributes.workflowId, farben: farben)
				}
			} compactLeading: {
				Text(state.stepTitle)
					.font(.system(size: 13, weight: .semibold))
					.foregroundStyle(farben.text)
					.lineLimit(1)
					.frame(maxWidth: 80, alignment: .leading)
			} compactTrailing: {
				Text("\(state.erledigt)/\(state.segments.count)")
					.font(.system(size: 13, weight: .semibold).monospacedDigit())
					.foregroundStyle(farben.akzent)
					.lineLimit(1)
					.minimumScaleFactor(0.7)
			} minimal: {
				WorkflowRing(erledigt: state.erledigt, gesamt: state.segments.count, akzent: farben.akzent)
					.frame(width: 22, height: 22)
			}
			.keylineTint(farben.akzent)
		}
	}
}
#endif
