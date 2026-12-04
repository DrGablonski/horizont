import SwiftUI

@main
struct HorizontApp: App {
	@State private var auth = AuthStore()
	@State private var theme = ThemeStore.shared

	init() {
		// UI-Tests: frischer Zustand vor dem ersten Login-Versuch (nur Debug).
		UITestSupport.prepareLaunch()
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
