import HorizontKit
import SwiftUI

extension AppStore: DialogSettingsStore {}

struct SettingsView: View {
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth
	@Environment(ThemeStore.self) private var theme
	@State private var showFeedback = false
	@AppStorage("hz.bugbtn.hidden") private var feedbackButtonHidden = false

	var body: some View {
		HorizontSettings(store: store, client: store.client, username: auth.user?.username ?? "Unbekannt",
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
				Toggle("Schwebender Melde-Button", isOn: Binding(
					get: { !feedbackButtonHidden }, set: { feedbackButtonHidden = !$0 }))
					.frame(minHeight: DS.touchTarget)
			}
		}
		.sheet(isPresented: $showFeedback) { FeedbackView().environment(store) }
	}
}
