import Foundation
import HorizontKit
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// Startschalter für die E2E-UI-Tests (siehe tests/apple/README.md).
///
/// `-HZUITestReset` startet die App wie frisch installiert: Zugangsdaten,
/// Einstellungen und Session-Cookies werden vor dem ersten Zugriff gelöscht,
/// damit jeder Test denselben Ausgangszustand hat. Den Server geben die Tests
/// über das Argument `-serverURL <url>` (Argument-Domain der UserDefaults)
/// vor – dort läuft der Mock-Server statt eines echten Horizont-Servers.
///
/// Nur in Debug-Builds aktiv; Release-Builds ignorieren das Argument.
enum UITestSupport {
	static let resetArgument = "-HZUITestReset"
	/// Gefolgt von einer Eintrags-ID: wie eine angetippte Terminerinnerung.
	static let openEntryArgument = "-HZUITestOpenEntry"

	@MainActor
	static func prepareLaunch() {
		#if DEBUG
		let arguments = CommandLine.arguments
		if let index = arguments.firstIndex(of: openEntryArgument), arguments.indices.contains(index + 1) {
			LocalReminders.open(.entry(arguments[index + 1]))
		}
		guard CommandLine.arguments.contains(resetArgument) else { return }
		Keychain.delete("username")
		Keychain.delete("password")
		if let bundleID = Bundle.main.bundleIdentifier {
			UserDefaults.standard.removePersistentDomain(forName: bundleID)
		}
		// Mitteilungen früherer Tests würden sonst die Oberfläche verdecken.
		UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
		UNUserNotificationCenter.current().removeAllDeliveredNotifications()
		let cookies = HTTPCookieStorage.shared
		cookies.cookies?.forEach(cookies.deleteCookie)
		#if canImport(UIKit)
		// Ohne Animationen laufen die UI-Tests schneller und stabiler.
		UIView.setAnimationsEnabled(false)
		#endif
		#endif
	}
}
