#if canImport(UIKit) && os(iOS)
import SwiftUI

/// Auf Mobilgeräten bleiben Aktionen und Formular beim Einblenden der Tastatur erreichbar.
struct DialogEditor<Fields: View>: View {
	let title: String
	let saveTitle: String
	let saveIdentifier: String
	let saving: Bool
	let canSave: Bool
	let hasChanges: Bool
	let error: String?
	let save: () -> Void
	@ViewBuilder let fields: () -> Fields

	@Environment(\.dismiss) private var dismiss
	@State private var confirmDiscard = false

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.lg) {
				Text(title)
					.font(DS.Typo.cardTitle)
					.accessibilityAddTraits(.isHeader)
				fields()
					.disabled(saving)
				if let error { ErrorBanner(message: error) }
			}
			.frame(maxWidth: 540, alignment: .leading)
			.padding(DS.Space.xl)
			.frame(maxWidth: .infinity)
		}
		.scrollDismissesKeyboard(.interactively)
		.safeAreaInset(edge: .bottom, spacing: 0) { actions }
		.foregroundStyle(DS.textPrimary)
		.tint(DS.accent)
		.background(DS.card.ignoresSafeArea())
		.interactiveDismissDisabled(saving || hasChanges)
		.alert("Entwurf verwerfen?", isPresented: $confirmDiscard) {
			Button("Weiter bearbeiten", role: .cancel) {}
			Button("Verwerfen", role: .destructive) { dismiss() }
		}
	}

	private var actions: some View {
		VStack(spacing: 0) {
			Rectangle().fill(DS.border).frame(height: 1)
			ViewThatFits(in: .horizontal) {
				HStack(spacing: DS.Space.sm) {
					cancelButton
					Spacer(minLength: DS.Space.sm)
					saveButton
				}
				VStack(alignment: .trailing, spacing: DS.Space.xs) {
					saveButton
					cancelButton
				}
			}
			.frame(maxWidth: 540)
			.padding(.horizontal, DS.Space.xl)
			.padding(.vertical, DS.Space.sm)
			.frame(maxWidth: .infinity)
		}
		.background(DS.card)
	}

	private var cancelButton: some View {
		Button {
			if hasChanges { confirmDiscard = true } else { dismiss() }
		} label: {
			Text("Abbrechen").frame(minHeight: 32)
		}
		.ghostButton()
		.keyboardShortcut(.cancelAction)
		.disabled(saving)
	}

	private var saveButton: some View {
		Button(action: save) {
			HStack(spacing: DS.Space.sm) {
				if saving { ProgressView().tint(DS.onAccent) }
				Text(saving ? "Wird gespeichert …" : saveTitle)
			}
		}
		.primaryButton()
		.disabled(!canSave || saving)
		.accessibilityIdentifier(saveIdentifier)
	}
}

struct DialogField<Content: View>: View {
	private let title: String
	private let content: Content

	init(_ title: String, @ViewBuilder content: () -> Content) {
		self.title = title
		self.content = content()
	}

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(title)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
				.accessibilityHidden(true)
			content
				.frame(maxWidth: .infinity, minHeight: DS.touchTarget, alignment: .leading)
		}
	}
}
#endif
