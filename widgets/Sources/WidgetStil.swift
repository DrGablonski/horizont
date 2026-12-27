import SwiftUI
import WidgetKit
import HorizontKit
#if os(iOS)
import HorizontUI
#elseif os(macOS)
import CoreText
#endif

enum WidgetSchrift {
	#if os(macOS)
	private static let registriert: Void = {
		guard let url = Bundle.main.url(forResource: "Manrope-Bold", withExtension: "ttf") else { return }
		CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
	}()
	#endif

	static func überschrift(_ größe: CGFloat) -> Font {
		#if os(iOS)
		HorizontFont.register()
		return .custom(HorizontFont.display, fixedSize: größe)
		#elseif os(macOS)
		_ = registriert
		return .custom("Manrope-Bold", fixedSize: größe)
		#else
		return .system(size: größe, weight: .bold)
		#endif
	}
}

/// Entspricht DesignSystem und ThemeStore der Mac-App. Bei entferntem Hintergrund
/// überlassen wir Kontrast und Akzent dem System, auch auf dem Sperrbildschirm.
struct WidgetFarben {
	let scheme: ColorScheme
	var monochrom = false

	func paar(_ hell: UInt64, _ dunkel: UInt64) -> Color {
		Self.sRGB(scheme == .dark ? dunkel : hell)
	}

	var text: Color { monochrom ? .primary : paar(0x152341, 0xF4F6FB) }
	var sekundär: Color { monochrom ? .secondary : paar(0x46526A, 0xB9C3D8) }
	var hintergrund: Color { monochrom ? .clear : paar(0xFFF8F0, 0x0A1329) }
	var akzent: Color { monochrom ? .primary : paar(0x984E2D, 0xFFCE9D) }
	var warnung: Color { monochrom ? .primary : paar(0xA62F14, 0xFF9F8C) }

	static let sperrbildschirm = WidgetFarben(scheme: .dark, monochrom: true)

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

/// Dieselben drei Ketten wie in HorizonSilhouette, ohne Bewegung. Die obere
/// freie Himmelsfläche fällt im Widget kürzer aus.
struct WidgetHintergrund: View {
	let farben: WidgetFarben
	let höhe: CGFloat

	var body: some View {
		farben.hintergrund.overlay(alignment: .top) {
			if !farben.monochrom {
				ZStack {
					LinearGradient(stops: [
						.init(color: farben.paar(0xA5CDEA, 0x0A1329), location: 0),
						.init(color: farben.paar(0xC3DEF1, 0x17234A), location: 0.18),
						.init(color: farben.paar(0xDDE8EE, 0x5D4D76), location: 0.34),
						.init(color: farben.paar(0xFFE6C8, 0xE08F80), location: 0.50),
						.init(color: farben.paar(0xFFD2A3, 0xFFBD87), location: 0.62)
					], startPoint: .top, endPoint: .bottom)
					Bergkette(index: 0).fill(farben.paar(0xD3B3B4, 0x2C3767))
					Bergkette(index: 1).fill(farben.paar(0xEBCFBF, 0x18244A))
					Bergkette(index: 2).fill(farben.hintergrund)
				}
				.frame(height: höhe)
				.accessibilityHidden(true)
			}
		}
	}
}

private struct Bergkette: Shape {
	let index: Int
	private static let ketten = RidgeGenerator.ridges()

	func path(in rect: CGRect) -> Path {
		let versatz: CGFloat = [70, 130, 180][index]
		var pfad = Path()
		pfad.addLines(Self.ketten[index].map {
			CGPoint(x: rect.minX + $0.x / 1600 * rect.width,
			        y: rect.minY + (22 + ($0.y + versatz) * 0.3) / 150 * rect.height)
		})
		pfad.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
		pfad.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
		pfad.closeSubpath()
		return pfad
	}
}

private struct RidgeGenerator {
	private var seed = 1729

	static func ridges() -> [[CGPoint]] {
		var generator = RidgeGenerator()
		return [
			generator.ridge([(0, 140), (186, 93), (290, 121), (362, 88), (413, 112), (494, 84), (533, 111), (566, 106), (649, 146), (729, 128), (810, 166), (903, 135), (950, 146), (1042, 112), (1083, 125), (1202, 65), (1285, 92), (1371, 71), (1600, 130)], 24),
			generator.ridge([(0, 85), (160, 122), (268, 91), (321, 123), (355, 117), (485, 166), (609, 125), (674, 159), (701, 155), (776, 180), (835, 173), (930, 188), (995, 150), (1093, 157), (1153, 116), (1220, 137), (1360, 112), (1600, 142)], 20),
			generator.ridge([(0, 77), (86, 19), (121, 53), (159, 41), (198, 92), (235, 78), (283, 124), (352, 144), (421, 177), (531, 169), (668, 197), (776, 217), (867, 222), (976, 196), (1051, 170), (1191, 161), (1336, 76), (1371, 85), (1450, 29), (1493, 57), (1528, 39), (1600, 81)], 19),
		]
	}

	private mutating func noise() -> CGFloat {
		seed = (seed * 16807) % 2147483647
		return CGFloat(seed) / 2147483647
	}

	private mutating func ridge(_ points: [(CGFloat, CGFloat)], _ size: CGFloat) -> [CGPoint] {
		let corners = points.map { CGPoint(x: $0.0, y: $0.1) }
		var line = [corners[0]]
		for (from, to) in zip(corners, corners.dropFirst()) { segment(from, to, size, into: &line) }
		return line
	}

	private mutating func segment(_ from: CGPoint, _ to: CGPoint, _ amplitude: CGFloat, into line: inout [CGPoint]) {
		if to.x - from.x < 5 {
			line.append(to)
			return
		}
		let middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2 + (noise() - 0.5) * amplitude)
		segment(from, middle, amplitude * 0.65, into: &line)
		segment(middle, to, amplitude * 0.65, into: &line)
	}
}

// MARK: – Startbildschirm

/// Die Bergketten liegen ausschließlich im entfernbaren Hintergrund. Im
/// getönten und klaren Modus nutzt der Inhalt die frei gewordene Höhe mit.
struct WidgetSeite<Inhalt: View>: View {
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme
	@Environment(\.widgetRenderingMode) private var mode
	@Environment(\.showsWidgetContainerBackground) private var zeigtHintergrund

	let snapshot: WidgetSnapshot?
	let titel: String
	var zusatz: String? = nil
	@ViewBuilder let inhalt: (WidgetFarben) -> Inhalt

	var body: some View {
		let groß = family == .systemLarge
		let klein = family == .systemSmall
		let farben = WidgetFarben(scheme: scheme, monochrom: mode != .fullColor || !zeigtHintergrund)
		let rand: CGFloat = klein ? 12 : 16
		let höhe: CGFloat = groß ? 68 : 32
		VStack(alignment: .leading, spacing: groß ? 10 : 5) {
			HStack(alignment: .firstTextBaseline, spacing: klein ? 4 : 6) {
				Text(titel)
					.font(WidgetSchrift.überschrift(groß ? 23 : (klein ? 17 : 19)))
					.tracking(-0.4)
					.foregroundStyle(farben.text)
				if let zusatz {
					Text(zusatz)
						.font(.custom("Georgia-Italic", fixedSize: groß ? 17 : (klein ? 13 : 14)))
						.foregroundStyle(farben.akzent)
						.widgetAccentable()
				}
			}
			.lineLimit(1)
			.minimumScaleFactor(0.75)
			if let snapshot {
				inhalt(farben)
				if let notice = snapshot.notice {
					WidgetHinweis(text: notice, farben: farben)
				}
			} else {
				WidgetLeer(text: "In Horizont anmelden", symbol: "person.crop.circle", farben: farben)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.padding(.horizontal, rand)
		.padding(.top, farben.monochrom ? rand : höhe)
		.padding(.bottom, groß ? 16 : 8)
		.containerBackground(for: .widget) { WidgetHintergrund(farben: farben, höhe: höhe) }
	}
}

struct WidgetHinweis: View {
	let text: String
	let farben: WidgetFarben

	var body: some View {
		Label(text, systemImage: "exclamationmark.triangle")
			.font(.system(size: 11, weight: .medium))
			.foregroundStyle(farben.warnung)
			.lineLimit(2)
			.minimumScaleFactor(0.85)
			.fixedSize(horizontal: false, vertical: true)
	}
}

struct WidgetLeer: View {
	let text: String
	let symbol: String
	let farben: WidgetFarben

	var body: some View {
		Label(text, systemImage: symbol)
			.font(.system(size: 13))
			.foregroundStyle(farben.sekundär)
			.lineLimit(2)
			.minimumScaleFactor(0.85)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
	}
}

/// Reserviert erst den Platz für Kopf und Hinweise. Nur ganze Zeilen zeigen,
/// einschließlich der 28 Punkte großen Trefferfläche für den Haken.
struct WidgetListe: View {
	@Environment(\.widgetFamily) private var family
	let einträge: [WidgetSnapshot.Item]
	let farben: WidgetFarben
	var heute: String? = nil

	var body: some View {
		GeometryReader { geo in
			let groß = family == .systemLarge
			let höhe: CGFloat = groß ? 32 : (family == .systemSmall ? 30 : 28)
			let platz = Int(geo.size.height / höhe)
			let mitRest = Int(max(0, geo.size.height - 15) / höhe)
			let restZeigen = einträge.count > platz && mitRest > 0
			let anzahl = min(einträge.count, restZeigen ? mitRest : platz)
			let verfügbar = geo.size.height - (restZeigen ? 15 : 0)
			let zeilenhöhe = min(36, verfügbar / CGFloat(max(1, anzahl)))
			VStack(alignment: .leading, spacing: 0) {
				ForEach(einträge.prefix(anzahl)) { item in
					WidgetZeile(item: item, farben: farben, heute: heute)
						.frame(height: zeilenhöhe)
				}
				if restZeigen {
					Text("+\(einträge.count - anzahl) weitere")
						.font(.system(size: 11, weight: .medium))
						.foregroundStyle(farben.sekundär)
						.lineLimit(1)
						.frame(height: 15)
				}
			}
		}
	}
}

/// Einheitliche Zeile wie in der App. Nur bei der Aufgabenliste braucht
/// eine zukünftige Aufgabe ein Datum, in „Demnächst“ steht es über der Gruppe.
struct WidgetZeile: View {
	@Environment(\.widgetFamily) private var family
	let item: WidgetSnapshot.Item
	let farben: WidgetFarben
	var heute: String? = nil
	var kompakt = false

	private var zusatz: String? {
		if !item.isTask {
			if item.allDay && family == .systemSmall { return nil }
			return HorizontZeit.zeitText(item)
		}
		guard let heute, item.dayKey != heute, let tag = HorizontZeit.datum(dayKey: item.dayKey) else { return nil }
		return HorizontZeit.kurzdatum(tag)
	}

	var body: some View {
		let klein = family == .systemSmall || kompakt
		let farbe = item.overdue ? farben.warnung : farben.sekundär
		HStack(spacing: klein ? 4 : 7) {
			if item.isTask && !item.completed {
				Button(intent: CompleteTaskIntent(calendarId: item.calendarId, uid: item.uid)) {
					Image(systemName: item.overdue ? "exclamationmark.circle" : "circle")
						.font(.system(size: klein ? 15 : 17))
						.foregroundStyle(farbe)
						.frame(width: 28, height: kompakt ? 24 : 28)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.accessibilityLabel(item.overdue ? "Überfällige Aufgabe abhaken: \(item.summary)" : "\(item.summary) abhaken")
				.padding(.horizontal, kompakt ? 0 : -5)
			} else if item.isTask {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(farben.sekundär)
					.frame(width: 18)
					.accessibilityLabel("Erledigt")
			} else {
				Circle()
					.fill(farben.monochrom ? .primary : WidgetFarben.color(hex: item.colorHex, fallback: farben.akzent))
					.frame(width: 8, height: 8)
					.frame(width: 18)
					.accessibilityLabel(item.allDay ? "Ganztägiger Termin" : "Termin")
					.widgetAccentable()
			}
			Text(item.summary)
				.font(.system(size: family == .systemSmall ? 12 : (kompakt ? 13 : 14)))
				.foregroundStyle(item.completed ? farben.sekundär : farben.text)
				.strikethrough(item.completed)
				.lineLimit(family == .systemSmall ? 2 : 1)
				.minimumScaleFactor(0.85)
				.frame(maxWidth: .infinity, alignment: .leading)
			if let zusatz {
				Text(zusatz)
					.font(.system(size: klein ? 11 : 13).monospacedDigit())
					.foregroundStyle(farbe)
					.layoutPriority(1)
			}
		}
		.lineLimit(1)
	}
}
