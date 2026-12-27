#if canImport(UIKit) && os(iOS)
import Observation
import SwiftUI

/// Weg der Landschaft. Alle Bereiche teilen ihn, damit sie beim Wechsel stehen bleibt.
@MainActor
@Observable
public final class LandscapeTravel {
	public internal(set) var distance = 0.0

	public init() {}
}

/// Bergketten im Abendrot hinter allen Bereichen. Die Konturen entstehen wie auf
/// der Website (site/pages/_home/Landscape.astro) aus demselben Startwert.
///
/// Als `.background` der ganzen Seite verwenden, ohne `ignoresSafeArea()`: Die
/// Ansicht füllt den Bildschirm selbst und richtet die Berge an der oberen Safe
/// Area aus, passend zu `pageTitlePlacement()`.
public struct HorizonSilhouette: View {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@Environment(\.horizontalSizeClass) private var horizontal
	@Environment(\.verticalSizeClass) private var vertical
	private let travel: LandscapeTravel
	private let titleTop: CGFloat?

	/// Unterkante der Landschaft in ihren eigenen Maßen.
	public static let height: CGFloat = 212
	/// Stelle der Landschaft, an der die Oberkante der Überschrift liegt.
	public static let titleLine: CGFloat = 168
	/// Schmalere Ansichten zeigen einen Ausschnitt, statt die Berge zu stauchen.
	private static let minRidgeWidth: CGFloat = 900

	/// - Parameters:
	///   - travel: Beim Blättern ziehen die Ketten mit, die vorderen weiter.
	///   - titleTop: Abstand der Überschrift zur Safe Area, sonst `DS.titleTop`.
	public init(travel: LandscapeTravel, titleTop: CGFloat? = nil) {
		self.travel = travel
		self.titleTop = titleTop
	}

	private static let sky: [Gradient.Stop] = [
		.init(color: .dynamic(light: 0xA5CDEA, dark: 0x0A1329), location: 0),
		.init(color: .dynamic(light: 0xC3DEF1, dark: 0x17234A), location: 0.34),
		.init(color: .dynamic(light: 0xDDE8EE, dark: 0x5D4D76), location: 0.46),
		.init(color: .dynamic(light: 0xFFE6C8, dark: 0xE08F80), location: 0.58),
		.init(color: .dynamic(light: 0xFFD2A3, dark: 0xFFBD87), location: 0.66),
	]
	private static let ridges: [(points: [CGPoint], drop: CGFloat, color: Color)] = {
		let shapes = RidgeGenerator.ridges()
		return [
			(shapes[0], 70, .dynamic(light: 0xD3B3B4, dark: 0x2C3767)),
			(shapes[1], 130, .dynamic(light: 0xEBCFBF, dark: 0x18244A)),
			(shapes[2], 180, DS.background),
		]
	}()

	public var body: some View {
		let shift: CGFloat = reduceMotion ? 0 : -travel.distance
		let top = titleTop ?? DS.titleTop(horizontal: horizontal, vertical: vertical)
		GeometryReader { proxy in
			let insets = proxy.safeAreaInsets
			let lift = insets.top + top - Self.titleLine
			Canvas { context, size in
				context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(DS.background))
				context.translateBy(x: 0, y: lift)
				let skyTop = min(0, -lift)
				context.fill(
					Path(CGRect(x: 0, y: skyTop, width: size.width, height: Self.height - skyTop)),
					with: .linearGradient(
						Gradient(stops: Self.sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: Self.height)))
				// Jede zweite Kachel ist gespiegelt, so geht die Kette endlos weiter.
				let width = max(size.width * 1.1, Self.minRidgeWidth)
				for (ridge, drift) in zip(Self.ridges, [8, 20, 38] as [CGFloat]) {
					let left = (size.width - width) / 2 + shift * drift
					var path = Path()
					let tiles = Int((-left / width).rounded(.down))...Int(((size.width - left) / width).rounded(.down))
					path.addLines(tiles.flatMap { tile in
						let mirrored = !tile.isMultiple(of: 2)
						let start = left + CGFloat(tile) * width
						return (mirrored ? ridge.points.reversed() : ridge.points).map {
							CGPoint(x: start + (mirrored ? 1600 - $0.x : $0.x) / 1600 * width,
							        y: 62 + ($0.y + ridge.drop) * 0.3)
						}
					})
					path.addLine(to: CGPoint(x: left + CGFloat(tiles.upperBound + 1) * width, y: Self.height + 1))
					path.addLine(to: CGPoint(x: left + CGFloat(tiles.lowerBound) * width, y: Self.height + 1))
					path.closeSubpath()
					context.fill(path, with: .color(ridge.color))
				}
			}
			.frame(width: proxy.size.width + insets.leading + insets.trailing,
			       height: proxy.size.height + insets.top + insets.bottom)
			.offset(x: -insets.leading, y: -insets.top)
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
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
#endif
