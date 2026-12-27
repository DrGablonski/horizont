#if canImport(UIKit) && os(iOS)
import SwiftUI
import UIKit

/// Design-Tokens von iPhone und iPad, dieselbe Palette wie auf dem Mac
/// (apple/Sources/Support/DesignSystem.swift): Nachtblau und Papier der Website,
/// Pfirsich als einziger Akzent. Flächen bleiben flach, die Landschaft ist der
/// einzige Schmuck.
public enum DS {

	// MARK: – Raster

	public enum Space {
		public static let xxs: CGFloat = 2
		public static let xs: CGFloat = 4
		public static let sm: CGFloat = 8
		public static let md: CGFloat = 12
		public static let lg: CGFloat = 16
		public static let xl: CGFloat = 24
		public static let xxl: CGFloat = 32
	}

	public enum Radius {
		public static let sm: CGFloat = 6
		public static let md: CGFloat = 8
		public static let lg: CGFloat = 12
		public static let xl: CGFloat = 16
		public static let pill: CGFloat = 999
	}

	/// Kleinste Fläche, die sich sicher mit dem Finger treffen lässt.
	public static let touchTarget: CGFloat = 44

	/// Seitenrand der Hauptansichten. Die aufgeklappte Kachel ragt 10 Punkte hinein.
	public static func pageInset(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 44 : 20
	}

	/// Abstand der Seitenüberschrift von der oberen Safe Area. Die Landschaft
	/// richtet sich danach aus (siehe `HorizonSilhouette`).
	public static func titleTop(horizontal: UserInterfaceSizeClass?, vertical: UserInterfaceSizeClass?) -> CGFloat {
		if vertical == .compact { return 24 }
		return horizontal == .regular ? 100 : 84
	}

	// MARK: – Farben (eigene Palette, nicht Systemfarben)

	/// Karten-/Popover-Fläche.
	public static let card = Color.dynamic(light: 0xFFFDFA, dark: 0x111C37)
	/// Erhöhte Fläche (aufgeklappte Kachel, Blätter).
	public static let cardElevated = Color.dynamic(light: 0xFFFFFF, dark: 0x18244A)
	/// Seitenhintergrund.
	public static let background = Color.dynamic(light: 0xFFF8F0, dark: 0x0A1329)
	/// Seitenspalten.
	public static let sidebar = Color.dynamic(light: 0xFAF0E5, dark: 0x080F21)
	/// Standard-Trennlinie.
	public static let border = Color.dynamicAlpha(light: (0x152341, 0.13), dark: (0xFFFFFF, 0.11))
	/// Kräftigere Kontur (Fokus, aktive Elemente).
	public static let borderStrong = Color.dynamicAlpha(light: (0x152341, 0.24), dark: (0xFFFFFF, 0.20))
	/// Primärtext.
	public static let textPrimary = Color.dynamic(light: 0x152341, dark: 0xF4F6FB)
	/// Sekundärtext.
	public static let textSecondary = Color.dynamic(light: 0x46526A, dark: 0xB9C3D8)
	/// Gedämpfter Text (Platzhalter, Meta).
	public static let textTertiary = Color.dynamic(light: 0x5B667D, dark: 0x93A0BA)
	/// Sehr dezente Füllfläche (Chips, Eingabefelder).
	public static let fillSubtle = Color.dynamicAlpha(light: (0x152341, 0.05), dark: (0xFFFFFF, 0.06))

	/// Erledigt.
	public static let success = Color.dynamic(light: 0x047553, dark: 0x5FD6A8)
	/// Überfällig und Fehler.
	public static let danger = Color.dynamic(light: 0xA62F14, dark: 0xFF9F8C)
	/// Hinweise.
	public static let warning = Color.dynamic(light: 0x954C06, dark: 0xFBC56B)

	/// Akzentfarbe als sRGB-Werte, z. B. für die Widget-Snapshots.
	public static let accentLight: UInt64 = 0x984E2D
	public static let accentDark: UInt64 = 0xFFCE9D
	public static let accent = Color.dynamic(light: accentLight, dark: accentDark)
	/// Schrift auf der Akzentfarbe. Nie Weiß verwenden: Dunkel ist der Akzent hell.
	public static let onAccent = Color.dynamic(light: 0xFFFFFF, dark: 0x291A16)
	/// Akzent-Tönung für aktive Elemente.
	public static let tintSoft = accent.opacity(0.14)

	// MARK: – Typografie

	/// Alle Stile wachsen mit Dynamic Type.
	public enum Typo {
		/// Überschriften der Seiten, wie auf der Website.
		public static var display: Font {
			HorizontFont.register()
			return .custom(HorizontFont.display, size: 34, relativeTo: .largeTitle)
		}
		public static let displayAccent = Font.custom("Georgia-Italic", size: 24, relativeTo: .title2)
		public static let cardTitle = Font.headline                  // Panel-/Workflow-Titel
		public static let entry = Font.body                          // Termine und Aufgaben
		public static let rowTitle = Font.body                       // Event-/Schritt-Titel
		public static let meta = Font.caption                        // Uhrzeit, Zähler
		public static let metaStrong = Font.caption.weight(.semibold)
		public static let chip = Font.caption2.weight(.medium)
	}
}

// MARK: – Farbhelfer

extension Color {
	/// Hell/Dunkel-Paar aus sRGB-Werten (0xRRGGBB), passt sich der Darstellung an.
	public static func dynamic(light: UInt64, dark: UInt64) -> Color {
		Color(uiColor: UIColor { traits in
			UIColor.dsSRGB(traits.userInterfaceStyle == .dark ? dark : light)
		})
	}

	/// Hell/Dunkel-Paar mit Alpha (Konturen, Füllflächen).
	public static func dynamicAlpha(light: (UInt64, CGFloat), dark: (UInt64, CGFloat)) -> Color {
		Color(uiColor: UIColor { traits in
			let (hex, alpha) = traits.userInterfaceStyle == .dark ? dark : light
			return UIColor.dsSRGB(hex).withAlphaComponent(alpha)
		})
	}

	/// Sekundärfarbe des Systems.
	public static var hzSecondaryLabel: Color { Color(uiColor: .secondaryLabel) }

	/// #rrggbb (wie CalDAV-Kalenderfarben), sonst neutral.
	public init(hex: String?) {
		guard let hex else { self = .hzSecondaryLabel; return }
		var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
		if s.hasPrefix("#") { s.removeFirst() }
		guard s.count == 6, let v = Int(s, radix: 16) else {
			self = .hzSecondaryLabel
			return
		}
		self = Color(
			red: Double((v >> 16) & 0xFF) / 255,
			green: Double((v >> 8) & 0xFF) / 255,
			blue: Double(v & 0xFF) / 255)
	}
}

extension UIColor {
	fileprivate static func dsSRGB(_ hex: UInt64) -> UIColor {
		UIColor(
			red: CGFloat((hex >> 16) & 0xFF) / 255,
			green: CGFloat((hex >> 8) & 0xFF) / 255,
			blue: CGFloat(hex & 0xFF) / 255,
			alpha: 1)
	}
}
#endif
