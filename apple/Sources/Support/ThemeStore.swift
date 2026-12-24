import AppKit
import Observation
import SwiftUI

/// Darstellung: ein Look mit Nacht- und Tagfassung, die Farben der Website.
enum AppDesign: String, CaseIterable, Identifiable {
	case system, light, dark

	var id: String { rawValue }

	var name: String {
		switch self {
		case .system: return "Automatisch"
		case .light: return "Hell"
		case .dark: return "Dunkel"
		}
	}

	/// nil folgt der Systemeinstellung.
	var nsAppearance: NSAppearance? {
		switch self {
		case .system: return nil
		case .light: return NSAppearance(named: .aqua)
		case .dark: return NSAppearance(named: .darkAqua)
		}
	}
}

/// Gewählte Darstellung, gespeichert in den UserDefaults.
@Observable
final class ThemeStore {
	static let shared = ThemeStore()

	static let accentLight: UInt64 = 0x984E2D
	static let accentDark: UInt64 = 0xFFCE9D

	private static let designKey = "hz.designID"

	var design: AppDesign {
		didSet {
			UserDefaults.standard.set(design.rawValue, forKey: Self.designKey)
			apply()
		}
	}

	private init() {
		let saved = UserDefaults.standard.string(forKey: Self.designKey) ?? ""
		// Frühere Farbdesigns behalten ihre Helligkeit.
		switch saved {
		case "paper": design = .light
		case "graphite", "ink", "violet": design = .dark
		default: design = AppDesign(rawValue: saved) ?? .system
		}
	}

	/// Alle DS-Farben folgen der Erscheinung von selbst.
	func apply() {
		NSApp.appearance = design.nsAppearance
	}
}
