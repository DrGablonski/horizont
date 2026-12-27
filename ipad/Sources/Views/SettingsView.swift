import HorizontKit
import SwiftUI

extension AppStore: DialogSettingsStore {}

struct SettingsView: View {
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth
	@Environment(ThemeStore.self) private var theme
	@State private var showFeedback = false

	var body: some View {
		if #available(iOS 18.0, *) {
			// Großes Blatt, damit Seitenleiste und Inhalt nebeneinander passen.
			NavigationStack { settings }.presentationSizing(.page)
		} else {
			NavigationStack { settings }
		}
	}

	@ViewBuilder private var settings: some View {
		if let client = auth.client {
			HorizontSettings(store: store, client: client, username: auth.user?.username ?? "Unbekannt",
			                 logout: { await auth.logout() }, changeServer: { url in
				auth.serverURL = url.absoluteString
				await auth.logout()
			}) {
				DialogSettingsSection("Darstellung") {
					Picker("Darstellung", selection: Binding(get: { theme.mode }, set: { theme.mode = $0 })) {
						ForEach(AppearanceMode.allCases) { mode in
							Text(mode == .system ? "Automatisch" : mode.label).tag(mode)
						}
					}
					.pickerStyle(.segmented)
					.labelsHidden()
					.frame(minHeight: DS.touchTarget)
				}
				DialogSettingsSection("Feedback") {
					Button {
						showFeedback = true
					} label: {
						Label("Fehler melden", systemImage: "ladybug")
					}
					.ghostButton()
				}
			}
			.sheet(isPresented: $showFeedback) { FeedbackView().environment(store) }
		}
	}
}
