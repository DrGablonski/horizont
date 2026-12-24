import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Startschalter für die E2E-UI-Tests (siehe tests/apple/README.md).
///
/// `-HZUITestReset` startet die App wie frisch installiert: Gespeicherte
/// Zugangsdaten bleiben unberührt, die Sitzung verwendet einen eigenen Cookie-Speicher,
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
		if let bundleID = Bundle.main.bundleIdentifier {
			UserDefaults.standard.removePersistentDomain(forName: bundleID)
		}
		#if canImport(UIKit)
		// Ohne Animationen laufen die UI-Tests schneller und stabiler.
		UIView.setAnimationsEnabled(false)
		#endif
		#endif
	}
}
