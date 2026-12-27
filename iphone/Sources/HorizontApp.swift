import HorizontKit
import SwiftUI

@main
struct HorizontApp: App {
	/// Muss zu `BGTaskSchedulerPermittedIdentifiers` in project.yml passen.
	private static let refreshTaskID = "de.hott.horizont.iphone.refresh"

	@State private var auth = AuthStore()
	@State private var theme = ThemeStore.shared
	@Environment(\.scenePhase) private var scenePhase

	init() {
		// UI-Tests: frischer Zustand vor dem ersten Login-Versuch (nur Debug).
		UITestSupport.prepareLaunch()
		// Vor dem Start-Ende anmelden, sonst geht das Antippen einer Mitteilung verloren.
		_ = LocalReminders.shared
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
					if phase == .background { BackgroundRefresh.schedule(taskID: Self.refreshTaskID) }
				}
		}
		// Hält Widgets und Mitteilungen aktuell, während die App nicht läuft.
		.backgroundTask(.appRefresh(Self.refreshTaskID)) {
			await Self.refreshInBackground()
		}
	}

	@MainActor
	private static func refreshInBackground() async {
		await BackgroundRefresh.run(
			taskID: refreshTaskID, groupID: AppGroup.id,
			accent: .init(light: DS.accentLight, dark: DS.accentDark),
			serverURL: UserDefaults.standard.string(forKey: "serverURL").flatMap(AuthStore.normalize))
	}
}
