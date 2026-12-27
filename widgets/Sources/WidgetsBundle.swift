import SwiftUI
import WidgetKit

/// Widget-Sammlung für iOS und macOS – gemeinsame Dateien in `widgets/Sources`.
///
/// Accessory-Familien (Sperrbildschirm) gibt es nur unter iOS, die Live
/// Activity ebenfalls.
@main
struct HorizontWidgets: WidgetBundle {
	var body: some Widget {
		HeuteWidget()
		AufgabenWidget()
		WorkflowWidget()
		DemnaechstWidget()
		#if os(iOS)
		HeuteAccessoryWidget()
		AufgabenAccessoryWidget()
		WorkflowAccessoryWidget()
		DemnaechstAccessoryWidget()
		WorkflowLiveActivity()
		#endif
	}
}