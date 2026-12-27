import HorizontKit
import SwiftUI

/// Auth-Gate: Login, Ladezustand oder Haupt-App (identisches Muster wie Mac).
struct RootView: View {
	@Environment(AuthStore.self) private var auth

	var body: some View {
		switch auth.status {
		case .checking:
			VStack(spacing: DS.Space.md) {
				BrandTile(size: 44)
				ProgressView()
					.tint(DS.accent)
				Text("Verbinde …")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.background(DS.background.ignoresSafeArea())
		case .guest:
			LoginView()
		case .authenticated:
			// Neuer AppStore pro Client (Login/Serverwechsel → frische Daten).
			PadMainView(client: auth.client!)
				.id(auth.client?.baseURL.absoluteString ?? "")
		}
	}
}

/// Die Hauptansichten aus HorizontUI.
struct PadMainView: View {
	@State private var store: AppStore

	init(client: APIClient) {
		_store = State(initialValue: AppStore(client: client))
	}

	var body: some View {
		HorizonMainView(store: store, screens: HorizonScreens(
			settings: { SettingsSheet().environment(store) },
			workflowEditor: { WorkflowEditorView(workflow: $0).environment(store) }))
			.environment(store)
	}
}

/// Die Einstellungen als Blatt mit „Fertig“.
private struct SettingsSheet: View {
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		SettingsView()
			// `SettingsView` bringt ihre eigene Navigationsleiste mit.
			.overlay(alignment: .topTrailing) {
				Button("Fertig") { dismiss() }
					.fontWeight(.semibold)
					.frame(minWidth: DS.touchTarget, minHeight: DS.touchTarget)
					.padding(.trailing, DS.Space.lg)
					.padding(.top, DS.Space.sm)
					.accessibilityIdentifier("settings.close")
			}
	}
}
