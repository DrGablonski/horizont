import UIKit
import Observation
import SwiftUI

/// Erscheinungsbild: System, Hell oder Dunkel. Die Farben selbst kommen aus
/// HorizontUI und folgen der Darstellung von allein.
///
/// Die Einstellung liegt in den App-Group-Defaults, damit auch die
/// Widget-Extension (eigener Prozess) sie sieht.
@Observable
final class ThemeStore {
	static let shared = ThemeStore()

	private static let modeKey = "hz.appearanceMode"

	/// Speicherort: App Group (Widgets lesen mit).
	private static let defaults: UserDefaults = AppGroup.defaults

	/// System / Dunkel / Hell.
	var mode: AppearanceMode {
		didSet {
			Self.defaults.set(mode.rawValue, forKey: Self.modeKey)
			apply()
		}
	}

	private init() {
		let raw = Self.defaults.string(forKey: Self.modeKey) ?? AppearanceMode.system.rawValue
		mode = AppearanceMode(rawValue: raw) ?? .system
	}

	/// Setzt die Darstellung aller Fenster.
	func apply() {
		let style = mode.uiUserInterfaceStyle
		#if !WIDGET_EXTENSION
		for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
			for window in scene.windows { window.overrideUserInterfaceStyle = style }
		}
		#endif
	}
}

// MARK: – Appearance-Modus

enum AppearanceMode: String, CaseIterable, Identifiable {
	case system, light, dark

	var id: String { rawValue }

	var label: String {
		switch self {
		case .system: return "System"
		case .light: return "Hell"
		case .dark: return "Dunkel"
		}
	}

	var icon: String {
		switch self {
		case .system: return "circle.lefthalf.filled"
		case .light: return "sun.max"
		case .dark: return "moon"
		}
	}

	var uiUserInterfaceStyle: UIUserInterfaceStyle {
		switch self {
		case .system: return .unspecified
		case .light: return .light
		case .dark: return .dark
		}
	}
}
