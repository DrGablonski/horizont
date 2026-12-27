#if canImport(UIKit) && os(iOS)
import SwiftUI

extension VerticalAlignment {
	/// Mitte der ersten Titelzeile: Dort stehen die Bedienelemente, auch wenn der
	/// Zusatz darunter umbricht.
	private enum TitleLine: AlignmentID {
		static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
	}

	fileprivate static let titleLine = VerticalAlignment(TitleLine.self)
}

/// Große Überschrift mit Zusatz in der Akzentfarbe. Passt beides nicht
/// nebeneinander, steht der Zusatz darunter.
public struct PageTitle: View {
	private let title: String
	private let accent: String?
	/// Beim Blättern fliegt die Überschrift mit ihrer Seite.
	private var flight: (pager: PeriodPager, index: Int)?

	public init(_ title: String, accent: String? = nil) {
		self.title = title
		self.accent = accent
	}

	fileprivate func flying(_ pager: PeriodPager, index: Int) -> PageTitle {
		var copy = self
		copy.flight = (pager, index)
		return copy
	}

	public var body: some View {
		let content = ViewThatFits(in: .horizontal) {
			HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
				headline.fixedSize()
				accentText
			}
			VStack(alignment: .leading, spacing: 0) {
				headline
				accentText
			}
		}
		.lineLimit(1)
		// Über der Tastatur darf die Überschrift nicht zusammenschrumpfen.
		.fixedSize(horizontal: false, vertical: true)
		if let flight { content.periodTitleFlight(flight.pager, index: flight.index) } else { content }
	}

	private var headline: some View {
		Text(title)
			.font(DS.Typo.display)
			.tracking(-1.2)
			.foregroundStyle(DS.textPrimary)
			.minimumScaleFactor(0.6)
			.accessibilityAddTraits(.isHeader)
			.alignmentGuide(.titleLine) { $0[VerticalAlignment.center] }
	}

	@ViewBuilder private var accentText: some View {
		if let accent {
			let text = Text(accent)
				.font(DS.Typo.displayAccent)
				.foregroundStyle(DS.accent)
				.minimumScaleFactor(0.7)
			if let flight { text.periodAccentFade(flight.pager, index: flight.index) } else { text }
		}
	}
}

/// Überschriften der Seiten eines Pagers, rechts daneben feste Bedienelemente.
public struct PagedTitle<Controls: View>: View {
	private let pager: PeriodPager
	private let title: (Int) -> PageTitle?
	private let controls: Controls

	public init(pager: PeriodPager, title: @escaping (Int) -> PageTitle?,
	            @ViewBuilder controls: () -> Controls) {
		self.pager = pager
		self.title = title
		self.controls = controls()
	}

	public var body: some View {
		HStack(alignment: .titleLine, spacing: DS.Space.md) {
			ZStack(alignment: .leading) {
				ForEach(pager.visible, id: \.self) { index in
					title(index)?.flying(pager, index: index)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			// Ein hereinfliegender Titel blendet vor den Bedienelementen aus,
			// statt unter ihnen durchzulaufen.
			.mask {
				HStack(spacing: 0) {
					Color.black
					LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
						.frame(width: DS.Space.md)
				}
				.padding(.leading, -DS.Space.xl * 4)
				.padding(.trailing, -DS.Space.md)
				.padding(.vertical, -DS.Space.xl)
			}
			controls
				.foregroundStyle(DS.textSecondary)
				.fixedSize()
		}
		.pageTitlePlacement()
	}
}

extension PagedTitle where Controls == EmptyView {
	public init(pager: PeriodPager, title: @escaping (Int) -> PageTitle?) {
		self.init(pager: pager, title: title) { EmptyView() }
	}
}

/// Pfeile zu den Nachbarseiten. Die Namen hört nur VoiceOver.
public struct PageArrows: View {
	private let pager: PeriodPager
	private let name: (Int) -> String

	public init(pager: PeriodPager, name: @escaping (Int) -> String) {
		self.pager = pager
		self.name = name
	}

	public var body: some View {
		HStack(spacing: 0) {
			arrow(-1, icon: "chevron.left")
			arrow(1, icon: "chevron.right")
		}
		// Der letzte Pfeil steht bündig mit dem Inhalt.
		.padding(.trailing, -DS.Space.md)
	}

	@ViewBuilder
	private func arrow(_ step: Int, icon: String) -> some View {
		let index = pager.goal + step
		if pager.range.contains(index) {
			let name = name(index)
			Button {
				pager.go(to: index)
			} label: {
				Image(systemName: icon)
					.font(.body)
					.foregroundStyle(DS.textTertiary)
					.frame(width: DS.touchTarget, height: DS.touchTarget)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.hoverEffect(.highlight)
			.accessibilityLabel(name)
			.accessibilityIdentifier("period.\(name)")
		} else {
			Color.clear.frame(width: DS.touchTarget, height: DS.touchTarget)
		}
	}
}

private struct TitleTopKey: EnvironmentKey {
	static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
	/// Abstand der Überschrift zur Safe Area, wenn darüber eine Leiste liegt.
	var horizonTitleTop: CGFloat? {
		get { self[TitleTopKey.self] }
		set { self[TitleTopKey.self] = newValue }
	}
}

private struct PageTitlePlacement: ViewModifier {
	@Environment(\.horizontalSizeClass) private var horizontal
	@Environment(\.verticalSizeClass) private var vertical
	@Environment(\.horizonTitleTop) private var titleTop

	func body(content: Content) -> some View {
		content
			.frame(minHeight: 46)
			// Ein Rahmen nur mit Mindesthöhe ließe sich über der Tastatur stauchen,
			// und die Überschrift liefe in den Inhalt darunter.
			.fixedSize(horizontal: false, vertical: true)
			.padding(.top, titleTop ?? DS.titleTop(horizontal: horizontal, vertical: vertical))
			.padding(.bottom, DS.Space.md)
	}
}

extension View {
	/// Die Überschrift sitzt in allen Bereichen auf derselben Höhe unter den Bergen.
	public func pageTitlePlacement() -> some View { modifier(PageTitlePlacement()) }

	/// Lange Listen laufen vor der Eingabezeile weich aus. `overflow` lässt Inhalt
	/// seitlich über die Liste hinausfliegen. Die Maske misst ohne negative
	/// Ränder: Was durch sie übersteht, braucht `overflow`, sonst wird es abgeschnitten.
	public func fadingBottom(overflow: CGFloat = 0) -> some View {
		mask {
			VStack(spacing: 0) {
				Color.black
				LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
					.frame(height: DS.Space.lg)
			}
			.padding(.horizontal, -overflow)
		}
	}
}
#endif
