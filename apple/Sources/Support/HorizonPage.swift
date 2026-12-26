import SwiftUI

// Gemeinsamer Aufbau von Startseite, Kalender, Workflows und Suche: Landschaft,
// Überschrift an fester Stelle, darunter der Inhalt, unten die Eingabezeile.

/// Große Überschrift mit Zusatz in der Akzentfarbe.
struct PageTitle: View {
	let title: String
	var accent: String? = nil
	/// Beim Blättern fliegt die Überschrift mit ihrer Seite.
	var flight: (pager: PeriodPager, index: Int)? = nil

	fileprivate func flying(_ pager: PeriodPager, index: Int) -> PageTitle {
		PageTitle(title: title, accent: accent, flight: (pager, index))
	}

	var body: some View {
		let row = HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
			Text(title)
				.font(DS.Typo.display)
				.tracking(-1.2)
				.foregroundStyle(DS.textPrimary)
				.minimumScaleFactor(0.7)
				.accessibilityAddTraits(.isHeader)
			if let accent {
				let text = Text(accent)
					.font(DS.Typo.displayAccent)
					.foregroundStyle(DS.accent)
					.fixedSize()
				if let flight { text.periodAccentFade(flight.pager, index: flight.index) } else { text }
			}
		}
		.lineLimit(1)
		if let flight { row.periodTitleFlight(flight.pager, index: flight.index) } else { row }
	}
}

/// Überschriften der Seiten, rechts daneben feste Bedienelemente.
struct PagedTitle<Controls: View>: View {
	let pager: PeriodPager
	let title: (Int) -> PageTitle?
	@ViewBuilder let controls: Controls

	var body: some View {
		HStack(spacing: DS.Space.xl) {
			ZStack(alignment: .leading) {
				ForEach(pager.visible, id: \.self) { index in
					title(index)?.flying(pager, index: index)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			controls
				.foregroundStyle(DS.textSecondary)
				.fixedSize()
				// Der letzte Pfeil steht bündig mit dem Inhalt.
				.padding(.trailing, -DS.Space.sm)
		}
		.pageTitlePlacement()
	}
}

/// Pfeile zu den Nachbarseiten. Mit `showsNames` erscheinen ihre Namen unter dem Mauszeiger.
struct PageArrows: View {
	let pager: PeriodPager
	var showsNames = true
	let name: (Int) -> String
	@State private var hovering = false

	var body: some View {
		HStack(spacing: DS.Space.xxs) {
			arrow(-1, icon: "chevron.left")
			arrow(1, icon: "chevron.right")
		}
		.onHover { hovering = $0 }
		.animation(.easeOut(duration: 0.2), value: hovering)
	}

	@ViewBuilder
	private func arrow(_ step: Int, icon: String) -> some View {
		let index = pager.goal + step
		if pager.range.contains(index) {
			let name = name(index)
			let naming = hovering && showsNames
			Button {
				pager.go(to: index)
			} label: {
				HStack(spacing: 6) {
					if step < 0 { Image(systemName: icon) }
					if naming { Text(name).transition(.opacity) }
					if step > 0 { Image(systemName: icon) }
				}
				.font(.system(size: 14))
				.foregroundStyle(hovering ? DS.textSecondary : DS.textTertiary)
				.frame(minWidth: 14, minHeight: 20)
			}
			.ghostButton()
			.help(name)
			.accessibilityLabel(name)
			.accessibilityIdentifier("period.\(name)")
		} else {
			Color.clear.frame(width: 30, height: 32)
		}
	}
}

extension View {
	/// Die Überschrift sitzt in allen Bereichen auf derselben Höhe unter den Bergen.
	func pageTitlePlacement() -> some View {
		frame(minHeight: 46)
			.padding(.top, 116)
			.padding(.bottom, DS.Space.md)
	}

	/// Lange Listen laufen vor der Eingabezeile weich aus. `overflow` lässt Inhalt
	/// seitlich über die Liste hinausfliegen. Die Maske misst ohne negative
	/// Ränder: Was durch sie übersteht, braucht `overflow`, sonst wird es abgeschnitten.
	func fadingBottom(overflow: CGFloat) -> some View {
		mask {
			VStack(spacing: 0) {
				Color.black
				LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
					.frame(height: DS.Space.lg)
			}
			.padding(.horizontal, -overflow)
		}
	}

	/// Fläche und Kontur der Eingabezeile.
	func composerField(focused: Bool) -> some View {
		// Capsule zeichnet mit Kontur an den Enden kleine Striche.
		let shape = RoundedRectangle(cornerRadius: 22, style: .circular)
		return padding(.horizontal, DS.Space.lg)
			.frame(height: 44)
			.background(DS.fillSubtle, in: shape)
			.overlay(shape.strokeBorder(focused ? DS.accent : DS.borderStrong))
			.contentShape(shape)
	}

	func composerPlacement() -> some View {
		padding(.top, DS.Space.sm).padding(.bottom, 28)
	}
}
