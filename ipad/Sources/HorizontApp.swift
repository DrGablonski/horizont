import HorizontKit
import SwiftUI

@main
struct HorizontApp: App {
	@State private var auth = AuthStore()
	@State private var theme = ThemeStore.shared

	init() {
		// UI-Tests: frischer Zustand vor dem ersten Login-Versuch (nur Debug).
		UITestSupport.prepareLaunch()
		// Vor dem Start-Ende anmelden, sonst geht das Antippen einer Mitteilung verloren.
		_ = TerminReminders.shared
	}

	var body: some Scene {
		WindowGroup {
			RootView()
				.environment(auth)
				.environment(theme)
				.task { theme.apply() }
		}
	}
}
