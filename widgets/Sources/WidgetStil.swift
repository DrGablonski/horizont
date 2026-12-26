import SwiftUI
import HorizontKit

// MARK: – Widget-Stil
//
// Bewusst eigenständig: keine Abhängigkeit von `DS`, `Theme`, `Chrome` oder
// `AmbientBackground` der einzelnen Apps – die Widget-Extension soll aus
// `widgets/Sources` alleinbaubar bleiben und auf iOS 17 und macOS 14 laufen.
// Die Farbwerte entsprechen `apple/Sources/Support/DesignSystem.swift`.
// Kein UIKit/AppKit: nur `Color(.sRGB, …)` und `ColorScheme`.

/// Abstände im 4-Punkt-Raster (wie `DS.Space` in den Apps).
enum WSRaster {
	static let xxs: CGFloat = 2
	static let xs: CGFloat = 4
	static let sm: CGFloat = 8
	static let md: CGFloat = 12
	static let lg: CGFloat = 16
	static let xl: CGFloat = 24
}

/// Eckenradien der Widget-Elemente.
enum WSRadius {
	static let sm: CGFloat = 6
	static let md: CGFloat = 10
	static let lg: CGFloat = 12
	static let pill: CGFloat = 999
}

/// Hell-/Dunkel-Farben für die Widgets.
///
/// Wird aus `@Environment(\.colorScheme)` erzeugt (siehe `WidgetFarben.aktuell()`),
/// damit Light und Dark korrekt aussehen, ohne AppKit-`NSColor`-Dynamik.
struct WidgetFarben {
	let textPrimary: Color
	let textSecondary: Color
	let textTertiary: Color
	/// Flächen-/Kartenfarbe des Widgets.
	let surface: Color
	let border: Color
	/// Sehr dezente Füllfläche (Chips, Fortschrittsbalken-Schiene).
	let fillSubtle: Color
	let danger: Color
	let success: Color
	let warning: Color
	/// Akzentfarbe aus dem Snapshot (App-Einstellung).
	let accent: Color

	init(accent snapAccent: WidgetSnapshot.Accent = WidgetSnapshot.empty.accent,
	     scheme: ColorScheme) {
		let dark = scheme == .dark
		func pair(_ light: UInt64, _ darkValue: UInt64) -> Color {
			WidgetFarben.sRGB(dark ? darkValue : light)
		}
		textPrimary = pair(0x152341, 0xF4F6FB)
		textSecondary = pair(0x46526A, 0xB9C3D8)
		textTertiary = pair(0x5B667D, 0x93A0BA)
		surface = pair(0xFFFDFA, 0x111C37)
		border = dark ? Color.white.opacity(0.11) : WidgetFarben.sRGB(0x152341, opacity: 0.13)
		fillSubtle = dark ? Color.white.opacity(0.06) : WidgetFarben.sRGB(0x152341, opacity: 0.05)
		success = pair(0x047553, 0x5FD6A8)
		danger = pair(0xA62F14, 0xFF9F8C)
		warning = pair(0x954C06, 0xFBC56B)
		accent = WidgetFarben.sRGB(dark ? snapAccent.dark : snapAccent.light)
	}

	/// sRGB-Wert (0xRRGGBB) in eine `Color` wandeln.
	static func sRGB(_ value: UInt64, opacity: Double = 1) -> Color {
		Color(.sRGB,
		      red: Double((value >> 16) & 0xFF) / 255.0,
		      green: Double((value >> 8) & 0xFF) / 255.0,
		      blue: Double(value & 0xFF) / 255.0,
		      opacity: opacity)
	}

	/// Kalenderfarbe aus dem Snapshot ("#RRGGBB", "#RGB" oder "RRGGBB") parsen.
	/// nil/ungültig → `fallback`.
	static func color(hex raw: String?, fallback: Color) -> Color {
		guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
		      !s.isEmpty else { return fallback }
		if s.hasPrefix("#") { s.removeFirst() }
		guard s.count == 3 || s.count == 6 || s.count == 8,
		      let value = UInt64(s, radix: 16) else { return fallback }
		if s.count == 3 {
			// Kurzform "#ABC" → "AABBCC"
			let r = (value >> 8) & 0xF, g = (value >> 4) & 0xF, b = value & 0xF
			return sRGB(UInt64(r * 0x11) << 16 | UInt64(g * 0x11) << 8 | UInt64(b * 0x11))
		}
		if s.count == 8 {
			// "RRGGBBAA" – Alpha auswerten
			let alpha = Double(value & 0xFF) / 255.0
			return sRGB(value >> 8, opacity: alpha)
		}
		return sRGB(value)
	}
}

// MARK: – Gemeinsame Flächen und Bausteine

/// Widget-Hintergrund: helle/dunkle Grundfläche mit dezentem Akzent-Schimmer.
/// Kein App-Hintergrund (`AmbientBackground`), damit die Extension eigenständig bleibt.
struct WidgetHintergrund: View {
	let accent: WidgetSnapshot.Accent
	@Environment(\.colorScheme) private var scheme

	var body: some View {
		let farben = WidgetFarben(accent: accent, scheme: scheme)
		ZStack {
			farben.surface
			RadialGradient(colors: [farben.accent.opacity(scheme == .dark ? 0.16 : 0.12),
			                       Color.clear],
			              center: .topTrailing, startRadius: 4, endRadius: 220)
		}
	}
}

/// Hinweis auf eine fehlgeschlagene Widget-Aktion (`snapshot.notice`).
struct WidgetHinweis: View {
	let text: String
	let farben: WidgetFarben

	var body: some View {
		HStack(spacing: WSRaster.xs) {
			Image(systemName: "exclamationmark.triangle.fill")
				.font(.system(size: 9))
				.foregroundStyle(farben.warning)
			Text(text)
				.font(.system(size: 9))
				.foregroundStyle(farben.textSecondary)
				.lineLimit(1)
			Spacer(minLength: 0)
		}
		.padding(.horizontal, WSRaster.xs)
		.padding(.vertical, 3)
		.background(farben.fillSubtle, in: RoundedRectangle(cornerRadius: WSRadius.sm))
	}
}

/// Kopfzeile jedes Widgets: Akzentpunkt + Titel.
struct WidgetKopf: View {
	let title: String
	let unterzeile: String?
	let farben: WidgetFarben

	var body: some View {
		HStack(spacing: WSRaster.xs) {
			Circle()
				.fill(farben.accent)
				.frame(width: 6, height: 6)
			VStack(alignment: .leading, spacing: 0) {
				Text(title)
					.font(.system(size: 12, weight: .semibold))
					.foregroundStyle(farben.textPrimary)
					.lineLimit(1)
				if let unterzeile {
					Text(unterzeile)
						.font(.system(size: 9))
						.foregroundStyle(farben.textTertiary)
						.lineLimit(1)
				}
			}
			Spacer(minLength: 0)
		}
	}
}

/// Anzeige „Stand HH:mm" (de_DE).
struct WidgetStand: View {
	let date: Date
	let farben: WidgetFarben

	var body: some View {
		Text("Stand \(HorizontZeit.uhrzeit(date))")
			.font(.system(size: 9))
			.foregroundStyle(farben.textTertiary)
	}
}

/// Zustand „noch nie in der App gewesen" – keine App-Group-Daten.
struct KeinSnapshotView: View {
	let farben: WidgetFarben

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.xs) {
			Image(systemName: "circle.dotted")
				.font(.system(size: 20, weight: .light))
				.foregroundStyle(farben.accent)
			Text("In Horizont anmelden")
				.font(.system(size: 12, weight: .medium))
				.foregroundStyle(farben.textPrimary)
			Text("Die App aktualisiert dieses Widget.")
				.font(.system(size: 10))
				.foregroundStyle(farben.textTertiary)
				.fixedSize(horizontal: false, vertical: true)
			Spacer(minLength: 0)
		}
	}
}

/// Eine Zeile (Termin oder Aufgabe) ohne Interaktion – Farbe aus dem Kalender,
/// Uhrzeit oder „ganztägig", erledigt durchgestrichen, überfällig rot markiert.
struct WidgetZeile: View {
	let item: WidgetSnapshot.Item
	let farben: WidgetFarben
	/// Uhrzeit ausblenden (Accessories mit wenig Platz).
	var ohneZeit: Bool = false

	var body: some View {
		let dot = item.overdue ? farben.danger
			: WidgetFarben.color(hex: item.colorHex, fallback: farben.accent)
		HStack(spacing: WSRaster.xs + 2) {
			Circle()
				.fill(dot)
				.frame(width: 6, height: 6)
			if !ohneZeit {
				Text(HorizontZeit.zeitText(item))
					.font(.system(size: 10).monospacedDigit())
					.foregroundStyle(item.allDay ? farben.textTertiary : farben.textSecondary)
					// „ganztägig“ ist etwas breiter als die Spalte.
					.lineLimit(1)
					.minimumScaleFactor(0.8)
					.frame(width: 42, alignment: .leading)
			}
			Text(item.summary)
				.font(.system(size: 12))
				.foregroundStyle(item.completed ? farben.textTertiary : farben.textPrimary)
				.strikethrough(item.completed)
				.lineLimit(1)
			if item.overdue {
				Image(systemName: "exclamationmark.circle.fill")
					.font(.system(size: 10))
					.foregroundStyle(farben.danger)
			}
			if item.isTask {
				Image(systemName: "checkmark.circle")
					.font(.system(size: 10))
					.foregroundStyle(farben.textTertiary)
			}
			Spacer(minLength: 0)
		}
	}
}