import HorizontKit
import SwiftUI

/// Auth-Gate: Login, Ladezustand oder Haupt-App (identisches Muster wie Mac/iPad).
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
			PhoneMainView(client: auth.client!)
				.id(auth.client?.baseURL.absoluteString ?? "")
		}
	}
}

/// Die Hauptansichten aus HorizontUI, dazu der schwebende „Fehler melden“-Knopf.
struct PhoneMainView: View {
	@State private var store: AppStore
	@State private var showFeedback = false

	init(client: APIClient) {
		_store = State(initialValue: AppStore(client: client))
	}

	var body: some View {
		HorizonMainView(store: store, screens: HorizonScreens(
			settings: { SettingsSheet().environment(store) },
			workflowEditor: { WorkflowEditingSheet(workflow: $0).environment(store) }))
			.environment(store)
			// Verschieb- und wegwischbar, in den Einstellungen wieder einblendbar.
			// Neben offener Kachel oder Tastatur läge er über Knöpfen.
			.overlayPreferenceValue(HorizonOccupiedKey.self) { occupied in
				if !occupied { FeedbackFloatingButton(isPresented: $showFeedback) }
			}
			.sheet(isPresented: $showFeedback) { FeedbackView().environment(store) }
	}
}

/// Die Einstellungen als Blatt mit „Fertig“.
private struct SettingsSheet: View {
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NavigationStack {
			SettingsView()
				.toolbar {
					ToolbarItem(placement: .confirmationAction) {
						Button("Fertig") { dismiss() }
							.accessibilityIdentifier("settings.close")
					}
				}
		}
	}
}
