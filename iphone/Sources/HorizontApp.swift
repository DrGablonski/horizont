import HorizontKit
import SwiftUI

@main
struct HorizontApp: App {
	@State private var auth = AuthStore()
	@State private var theme = ThemeStore.shared
	@Environment(\.scenePhase) private var scenePhase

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
				// Beim Verlassen der App den nächsten Hintergrundlauf einbuchen;
				// iOS entscheidet dann selbst, wann er startet.
				.onChange(of: scenePhase) { _, phase in
					if phase == .background { BackgroundRefresh.schedule() }
				}
		}
		// Periodischer Hintergrundlauf (auch nachts); Details in BackgroundRefresh.
		.backgroundTask(.appRefresh(BackgroundRefresh.taskId)) {
			await BackgroundRefresh.run()
		}
	}
}
