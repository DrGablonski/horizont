import Foundation

/// Gemeinsamer Speicher für macOS-App und Widget-Extension (App Group).
///
/// Die Group-ID beginnt mit dem Team-Präfix (`2BKRSMQG7C.`) – Reverse-DNS-IDs
/// ohne Präfix bräuchten ein Provisioning-Profil; mit Team-Präfix kommt macOS
/// bei der Entwicklung ohne aus.
///
/// Widgets laufen in einem eigenen Prozess ohne Login-Session – die App legt
/// nach jedem Laden einen JSON-Snapshot in den Container, den die Widgets lesen.
enum AppGroup {
	/// Muss zu den Entitlements in apple/project.yml passen.
	static let id = "2BKRSMQG7C.de.hott.horizont"

	static var defaults: UserDefaults {
		UserDefaults(suiteName: id) ?? .standard
	}

	static var container: URL? {
		FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
	}
}