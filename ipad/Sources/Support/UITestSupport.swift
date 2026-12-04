import Foundation
import HorizontKit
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

	static func prepareLaunch() {
		#if DEBUG
		guard CommandLine.arguments.contains(resetArgument) else { return }
		Keychain.delete("username")
		Keychain.delete("password")
		if let bundleID = Bundle.main.bundleIdentifier {
			UserDefaults.standard.removePersistentDomain(forName: bundleID)
		}
		let cookies = HTTPCookieStorage.shared
		cookies.cookies?.forEach(cookies.deleteCookie)
		#if canImport(UIKit)
		// Ohne Animationen laufen die UI-Tests schneller und stabiler.
		UIView.setAnimationsEnabled(false)
		#endif
		#endif
	}
}
