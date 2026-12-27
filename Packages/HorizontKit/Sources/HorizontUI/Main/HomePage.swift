#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Startseite: Vergangenheit, Jetzt und Zukunft liegen nebeneinander. Zu sehen
/// ist immer ein Zeitraum, Wischen und die Pfeile wechseln.
struct HomePage: View {
	private struct Day: Identifiable {
		let key: String
		let date: Date
		let events: [EventItem]
		var id: String { key }
	}

	/// Was alle drei Seiten brauchen.
	private struct Model {
		let home: MainEventsResponse
		let today: Date
		let past, current, future: [Day]
		/// Es gibt Einträge, aber der Filter blendet alle aus.
		let filteredEmpty: Bool
	}

	let store: any HorizonStore
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.horizontalSizeClass) private var horizontal

	var body: some View {
		Group {
			if let home = store.home, !home.configured, home.error == nil {
				EmptyStateView(
					title: "Kein Kalender verbunden",
					systemImage: "calendar.badge.exclamationmark",
					description: "Verbinde einen Kalender in den Einstellungen.",
					actionTitle: "Einstellungen öffnen",
					action: { nav.sheet = .settings })
			} else if let home = store.home, home.configured {
				TimelineView(.periodic(from: .now, by: 60)) { context in
					horizon(model(home, now: context.date), now: context.date)
				}
			} else if !store.homeBusy, let error = store.homeError ?? store.home?.error {
				EmptyStateView(
					title: store.offline ? "Keine Verbindung zum Server" : "Einträge konnten nicht geladen werden",
					systemImage: store.offline ? "wifi.slash" : "exclamationmark.triangle",
					description: error,
					actionTitle: "Erneut versuchen",
					action: reload)
			} else {
				ProgressView()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.accessibilityLabel("Einträge werden geladen")
			}
		}
		.task {
			if store.home == nil && !store.homeBusy { await store.loadHome() }
		}
	}

	// MARK: – Aufbau

	private func model(_ home: MainEventsResponse, now: Date) -> Model {
		let today = Fmt.dayKey(home.todayKey) ?? Calendar.current.startOfDay(for: now)
		let currentKeys = (0..<3)
			.compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
			.map(Fmt.dayKeyFormatter.string)
		let groups = Dictionary(grouping: home.panels.flatMap(\.days), by: \.dayKey).mapValues { days in
			days.flatMap(\.events).filter { $0.kind != "task" || $0.completed != true }
		}
		let visible = groups.mapValues { $0.filter { nav.isIncluded($0.calendarId) } }.filter { !$0.value.isEmpty }
		func days(_ keys: [String]) -> [Day] {
			keys.compactMap { key in
				Fmt.dayKey(key).map { Day(key: key, date: $0, events: sorted(visible[key] ?? [])) }
			}
		}
		return Model(
			home: home, today: today,
			past: days(visible.keys.filter { $0 < home.todayKey }.sorted(by: >)),
			current: days(currentKeys),
			future: days(visible.keys.filter { $0 > (currentKeys.last ?? home.todayKey) }.sorted()),
			filteredEmpty: visible.isEmpty && groups.values.contains { !$0.isEmpty })
	}

	private func horizon(_ model: Model, now: Date) -> some View {
		GeometryReader { geometry in
			let width = geometry.size.width
			// Drei Spalten erst ab der Breite eines Tablets im Querformat; hochkant
			// stehen die Tage untereinander.
			let columns = width >= 1050
			VStack(alignment: .leading, spacing: 0) {
				PagedTitle(pager: nav.pager) { index in
					title(index, model: model)
				} controls: {
					PageArrows(pager: nav.pager) { HorizonNavigation.Period.allCases[$0].rawValue }
				}
				.padding(.horizontal, DS.pageInset(horizontal))

				PeriodPages(pager: nav.pager) { index in
					page(index) {
						status(model.home)
						if model.filteredEmpty {
							VStack(alignment: .leading, spacing: DS.Space.sm) {
								Text("Keine Einträge in den ausgewählten Kalendern.")
									.foregroundStyle(DS.textSecondary)
								Button("Filter zurücksetzen") { nav.hiddenCalendars.removeAll() }
									.frame(minHeight: DS.touchTarget)
							}
							.periodFlight(nav.pager, index: index)
						} else {
							switch HorizonNavigation.Period.allCases[index] {
							case .past:
								dayGrid(model.past, index: index, width: width,
								        empty: "In diesem Zeitraum gibt es keine Einträge.")
							case .now:
								currentDays(model.current, index: index, columns: columns, now: now)
							case .future:
								dayGrid(model.future, index: index, width: width,
								        empty: "Danach ist noch nichts geplant.")
							}
						}
					}
				}
				.fadingBottom(overflow: DS.pageInset(horizontal))

				HorizonComposer(store: store)
			}
			.periodSwipe(nav.pager)
		}
	}

	private func page(_ index: Int, @ViewBuilder content: () -> some View) -> some View {
		let rows = VStack(alignment: .leading, spacing: DS.Space.lg, content: content)
		return ScrollViewReader { proxy in
			ScrollView {
				rows
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, DS.pageInset(horizontal))
					.padding(.bottom, DS.Space.lg)
					.id("home.top")
			}
			.onChange(of: nav.topRequest) { proxy.scrollTo("home.top", anchor: .top) }
			.scrollDismissesKeyboard(.interactively)
			.refreshable { await store.refresh() }
			.accessibilityIdentifier("home.page.\(index)")
			.revealsEditor(proxy)
		}
	}

	private func title(_ index: Int, model: Model) -> PageTitle {
		let period = HorizonNavigation.Period.allCases[index]
		return PageTitle(
			"\(period.rawValue).",
			accent: period == .now
				? model.today.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Fmt.german))
				: model.home.panels.first { $0.id == period.panelID }?.subtitle)
	}

	// MARK: – Tage

	@ViewBuilder
	private func currentDays(_ days: [Day], index: Int, columns: Bool, now: Date) -> some View {
		let nowMs = Int(now.timeIntervalSince1970 * 1000)
		let layout = columns
			? AnyLayout(WeightedColumns(weights: [1.35, 1, 1], spacing: 36))
			: AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Space.lg))
		layout {
			ForEach(Array(days.enumerated()), id: \.element.id) { number, day in
				let name = number == 0 ? "Heute" : number == 1 ? "Morgen" : weekday(day.date)
				dayColumn(name, day: day, index: index, column: columns ? number : 0, columns: columns ? 3 : 1,
				          emphasized: number == 0, endedBefore: number == 0 ? nowMs : nil)
			}
		}
	}

	@ViewBuilder
	private func dayGrid(_ days: [Day], index: Int, width: CGFloat, empty: String) -> some View {
		if days.isEmpty {
			Text(empty).foregroundStyle(DS.textSecondary).periodFlight(nav.pager, index: index)
		} else {
			let wide = width >= 600
			LazyVGrid(
				columns: wide
					? [GridItem(.adaptive(minimum: 230), spacing: 36, alignment: .top)]
					: [GridItem(.flexible(), alignment: .top)],
				alignment: .leading, spacing: wide ? DS.Space.xl : DS.Space.lg
			) {
				ForEach(Array(days.enumerated()), id: \.element.id) { number, day in
					let date = day.date.formatted(.dateTime.day().month(.wide).locale(Fmt.german))
					dayColumn("\(weekday(day.date)), \(date)", day: day, index: index,
					          column: wide ? number % 3 : 0, columns: wide ? 3 : 1)
				}
			}
		}
	}

	private func dayColumn(_ name: String, day: Day, index: Int, column: Int, columns: Int,
	                       emphasized: Bool = false, endedBefore: Int? = nil) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			DayHeading(name, emphasized: emphasized)
				.periodFlight(nav.pager, index: index, column: column, columns: columns)
			if day.events.isEmpty {
				Text("Nichts geplant")
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textTertiary)
					.frame(minHeight: 36)
					.periodFlight(nav.pager, index: index, column: column, columns: columns, row: 1)
			}
			ForEach(Array(day.events.enumerated()), id: \.element.id) { row, event in
				EntryRow(
					event: event,
					slot: EntryEditing.slot(day.key, event),
					isPast: event.kind != "task" && !event.allDay && endedBefore.map { event.endMs < $0 } == true)
					.periodFlight(nav.pager, index: index, column: column, columns: columns, row: row + 1)
			}
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}

	/// Überfälliges zuerst, dann Termine nach Uhrzeit, dann offene Aufgaben.
	private func sorted(_ events: [EventItem]) -> [EventItem] {
		func rank(_ event: EventItem) -> Int {
			if event.kind == "task" { return event.overdue == true ? 0 : event.dueKey != nil ? 3 : 4 }
			return event.allDay ? 1 : 2
		}
		return events.enumerated().sorted { a, b in
			let ranks = (rank(a.element), rank(b.element))
			if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
			if ranks.0 == 2, a.element.startMs != b.element.startMs { return a.element.startMs < b.element.startMs }
			return a.offset < b.offset
		}.map(\.element)
	}

	// MARK: – Hinweise

	@ViewBuilder
	private func status(_ home: MainEventsResponse) -> some View {
		if store.offline {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: "wifi.slash")
					.foregroundStyle(DS.warning)
					.accessibilityHidden(true)
				Text(store.lastSync.map {
					"Offline, Stand vom \($0.formatted(.dateTime.day().month().hour().minute().locale(Fmt.german)))"
				} ?? "Offline")
					.accessibilityIdentifier("home.lastSync")
				Spacer(minLength: DS.Space.sm)
				Button("Erneut versuchen", action: reload)
					.frame(minHeight: DS.touchTarget)
			}
			.font(.callout)
			.foregroundStyle(DS.textSecondary)
		} else if let error = store.homeError ?? home.error {
			ErrorBanner(message: error, retry: reload)
		}
	}

	private func reload() {
		Task { await store.loadHome() }
	}

	private func weekday(_ date: Date) -> String {
		date.formatted(.dateTime.weekday(.wide).locale(Fmt.german))
	}
}

/// Überschrift eines Tages oder einer Spalte.
struct DayHeading: View {
	private let text: String
	private let emphasized: Bool

	init(_ text: String, emphasized: Bool = false) {
		self.text = text
		self.emphasized = emphasized
	}

	var body: some View {
		Text(text)
			.font(.subheadline.weight(.semibold))
			.foregroundStyle(emphasized ? DS.textPrimary : DS.textSecondary)
			.accessibilityAddTraits(.isHeader)
			.padding(.bottom, DS.Space.xs)
	}
}

/// Spalten mit festen Breitenanteilen, oben bündig.
private struct WeightedColumns: Layout {
	let weights: [CGFloat]
	let spacing: CGFloat

	private func widths(_ total: CGFloat) -> [CGFloat] {
		let free = max(0, total - spacing * CGFloat(weights.count - 1))
		let sum = weights.reduce(0, +)
		return weights.map { free * $0 / sum }
	}

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 0)).width
		let heights = zip(subviews, widths(width)).map {
			$0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height
		}
		return CGSize(width: width, height: heights.max() ?? 0)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		var x = bounds.minX
		for (view, width) in zip(subviews, widths(bounds.width)) {
			view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: nil))
			x += width + spacing
		}
	}
}
#endif
