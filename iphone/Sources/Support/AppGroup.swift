import Foundation

/// Gemeinsamer Speicher für iPad-App und Widget-Extension (App Group).
///
/// Widgets laufen in einem eigenen Prozess ohne Login-Session – die App legt
/// deshalb nach jedem Laden einen JSON-Snapshot in den App-Group-Container,
/// den die Widgets lesen. Theme-Einstellungen liegen in denselben Defaults.
enum AppGroup {
	/// Muss zu den Entitlements in iphone/project.yml passen.
	static let baseId = "group.de.hott.horizont.iphone"

	/// Tatsächlich zugewiesene Gruppe. Beim Sideloading (Sideloop/AltServer)
	/// wird die Gruppe als `<baseId>.<TEAMID>` neu registriert und im
	/// Info.plist von App und Extension unter `ALTAppGroups` hinterlegt.
	static let id: String = {
		let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
		return groups.first { $0.hasPrefix(baseId) } ?? baseId
	}()

	static var defaults: UserDefaults {
		UserDefaults(suiteName: id) ?? .standard
	}

	static var container: URL? {
		FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
	}
}
