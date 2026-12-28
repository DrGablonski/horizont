#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Kopfleiste im Himmel: Reiter, Kalenderfilter, Suche und Einstellungen. Bei
/// großer Schrift oder wenig Breite rutschen die Reiter in eine zweite Zeile.
struct HorizonBar: View {
	let store: any HorizonStore
	@Bindable var nav: HorizonNavigation

	@Environment(\.horizontalSizeClass) private var horizontal
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@FocusState private var searching: Bool

	var body: some View {
		Group {
			if nav.showsSearch || nav.isSearching {
				searchRow
			} else {
				ViewThatFits(in: .horizontal) {
					if horizontal == .regular { centeredRow }
					row(spacing: DS.Space.lg, action: DS.touchTarget)
					row(spacing: 10, action: 40)
					wrappedRows
				}
			}
		}
		.padding(.horizontal, DS.pageInset(horizontal))
		.frame(maxWidth: .infinity, minHeight: DS.touchTarget)
		// Größer passen die drei Reiter auf kleinen Telefonen nicht nebeneinander.
		.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
		.foregroundStyle(DS.textSecondary)
	}

	// MARK: – Anordnung

	private var centeredRow: some View {
		HStack(spacing: 0) {
			// Gegengewicht zu den Aktionen, damit die Reiter mittig stehen.
			Color.clear.frame(width: 3 * DS.touchTarget, height: 1)
			Spacer(minLength: DS.Space.lg)
			tabs(spacing: DS.Space.xl)
			Spacer(minLength: DS.Space.lg)
			actions(width: DS.touchTarget)
		}
	}

	private func row(spacing: CGFloat, action: CGFloat) -> some View {
		HStack(spacing: 0) {
			tabs(spacing: spacing)
			Spacer(minLength: DS.Space.sm)
			actions(width: action)
		}
	}

	private var wrappedRows: some View {
		VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 0) {
				Spacer(minLength: 0)
				actions(width: DS.touchTarget)
			}
			ViewThatFits(in: .horizontal) {
				tabs(spacing: DS.Space.lg)
				ScrollView(.horizontal) { tabs(spacing: DS.Space.lg) }
					.scrollIndicators(.hidden)
			}
		}
	}

	// MARK: – Reiter

	private func tabs(spacing: CGFloat) -> some View {
		HStack(spacing: spacing) {
			ForEach(HorizonNavigation.Section.allCases) { section in
				let selected = section == nav.section
				Button {
					nav.select(section)
				} label: {
					Text(section.rawValue)
						.font(.subheadline.weight(selected ? .semibold : .regular))
						.foregroundStyle(selected ? DS.textPrimary : DS.textSecondary)
						.fixedSize()
						.padding(.vertical, DS.Space.xs)
						.anchorPreference(key: TabBounds.self, value: .bounds) { [section.index: $0] }
						.frame(minHeight: DS.touchTarget)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.accessibilityAddTraits(selected ? .isSelected : [])
				.accessibilityIdentifier("nav.\(section.rawValue)")
			}
		}
		.overlayPreferenceValue(TabBounds.self) { underline($0) }
	}

	/// Ein Strich für alle Reiter: Er gleitet mit dem Wischen und nach dem Antippen.
	private func underline(_ bounds: [Int: Anchor<CGRect>]) -> some View {
		GeometryReader { proxy in
			let last = HorizonNavigation.Section.allCases.count - 1
			let position = reduceMotion ? Double(nav.section.index) : min(max(nav.sectionPager.position, 0), Double(last))
			let from = Int(position), to = min(from + 1, last)
			if let a = bounds[from], let b = bounds[to] {
				let first = proxy[a], second = proxy[b], part = position - Double(from)
				Capsule()
					.fill(DS.accent)
					.frame(width: first.width + (second.width - first.width) * part, height: 2)
					.offset(x: first.minX + (second.minX - first.minX) * part, y: first.maxY - 2)
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}

	// MARK: – Aktionen

	private func actions(width: CGFloat) -> some View {
		HStack(spacing: 0) {
			// Workflows haben keinen Kalender.
			if nav.section != .workflows { filterMenu(width: width) }
			icon("magnifyingglass", "Suchen", width: width) { nav.showsSearch = true }
				.accessibilityIdentifier("nav.search")
			icon("gearshape", "Einstellungen", width: width) { nav.sheet = .settings }
				.accessibilityIdentifier("nav.settings")
		}
		// Die Symbole stehen bündig mit dem Seitenrand.
		.padding(.trailing, -DS.Space.md)
	}

	private func icon(_ name: String, _ label: String, width: CGFloat, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Image(systemName: name)
				.font(.body)
				.frame(minWidth: width, minHeight: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.hoverEffect(.highlight)
		.accessibilityLabel(label)
	}

	private func filterMenu(width: CGFloat) -> some View {
		let available = store.calendars.filter { !$0.hidden }
		let count = nav.hiddenCalendars.count
		return Menu {
			Section("Nur vorübergehend ausblenden") {
				ForEach(available) { calendar in
					Toggle([calendar.name, calendar.connectionName].compactMap { $0 }.joined(separator: " · "),
					       isOn: Binding(
					       	get: { nav.isIncluded(calendar.id) },
					       	set: { included in
					       		if included { nav.hiddenCalendars.remove(calendar.id) }
					       		else { nav.hiddenCalendars.insert(calendar.id) }
					       	}))
				}
				.menuActionDismissBehavior(.disabled)
			}
			Button("Alle anzeigen") { nav.hiddenCalendars.removeAll() }
				.disabled(count == 0)
		} label: {
			HStack(spacing: DS.Space.xs) {
				Image(systemName: "line.3.horizontal.decrease")
				if count > 0 { Text("\(available.count - count)/\(available.count)").font(.subheadline) }
			}
			.foregroundStyle(count > 0 ? DS.accent : DS.textSecondary)
			.frame(minWidth: width, minHeight: DS.touchTarget)
			.contentShape(Rectangle())
		}
		.disabled(available.count < 2 && count == 0)
		.accessibilityLabel("Kalender filtern")
		.accessibilityValue(count == 0 ? "Alle sichtbar" : "\(available.count - count) von \(available.count)")
		.accessibilityIdentifier("nav.filter")
	}

	// MARK: – Suche

	private var searchRow: some View {
		HStack(spacing: DS.Space.sm) {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: "magnifyingglass").accessibilityHidden(true)
				TextField("Suchen", text: $nav.query, prompt: dsPrompt("Termine, Aufgaben, Workflows"))
					.textFieldStyle(.plain)
					.foregroundStyle(DS.textPrimary)
					.focused($searching)
					.submitLabel(.search)
					.autocorrectionDisabled()
					.accessibilityLabel("Suchen")
					.accessibilityIdentifier("global.search")
			}
			.padding(.horizontal, DS.Space.md)
			.frame(minHeight: DS.touchTarget)
			.background {
				RoundedRectangle(cornerRadius: 22, style: .circular).fill(DS.background.opacity(0.85))
			}
			.overlay {
				RoundedRectangle(cornerRadius: 22, style: .circular)
					.strokeBorder(searching ? DS.accent : DS.borderStrong)
					.allowsHitTesting(false)
			}
			.dismissesKeyboardOnOutsideTap()
			icon("xmark", "Suche schließen", width: DS.touchTarget) {
				searching = false
				nav.closeSearch()
			}
			.padding(.trailing, -DS.Space.md)
		}
		.onKeyPress(.escape) {
			searching = false
			nav.closeSearch()
			return .handled
		}
		// Das Feld muss erst stehen, bevor es den Fokus annimmt.
		.task { if nav.query.isEmpty { searching = true } }
	}
}

private struct TabBounds: PreferenceKey {
	static let defaultValue: [Int: Anchor<CGRect>] = [:]

	static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
		value.merge(nextValue()) { $1 }
	}
}
#endif
