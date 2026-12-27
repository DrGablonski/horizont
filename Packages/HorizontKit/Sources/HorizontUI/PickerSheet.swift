#if canImport(UIKit) && os(iOS)
import SwiftUI

/// Inhalt eines Auswahl-Popovers, auf schmalen Geräten ein halbhohes Blatt.
struct PickerSheet<Content: View>: View {
	@Environment(\.dismiss) private var dismiss
	@ViewBuilder let content: Content

	var body: some View {
		ScrollView {
			VStack(spacing: DS.Space.sm) {
				HStack {
					Spacer()
					Button("Fertig") { dismiss() }
						.fontWeight(.semibold)
						.frame(minHeight: DS.touchTarget)
				}
				content
			}
			.padding(.horizontal, DS.Space.lg)
			.padding(.vertical, DS.Space.sm)
		}
		.tint(DS.accent)
		.frame(minWidth: 320, idealWidth: 360, minHeight: 340, idealHeight: 440)
		.presentationDetents([.medium, .large])
		.presentationBackground(DS.cardElevated)
	}
}
#endif
