import HorizontKit
import SwiftUI

/// Startseite: Vergangenheit, Jetzt und Zukunft liegen nebeneinander. Zu sehen
/// ist immer ein Zeitraum, Scrollen, Pfeiltasten und die Pfeile oben wechseln.
struct HomeView: View {
	private struct Day: Identifiable {
		let key: String
		let date: Date
		let events: [EventItem]
		var id: String { key }
	}

	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@Environment(\.openSettings) private var openSettings
	@State private var metrics = PeriodListMetrics()
	@State private var naming = false

	private static let space = "home"

	var body: some View {
		Group {
			if let home = store.home, !home.configured, home.error == nil {
				EmptyStateView(
					title: "Kein Kalender verbunden",
					systemImage: "calendar.badge.exclamationmark",
					description: "Verbinde einen Kalender in den Einstellungen.",
					actionTitle: "Einstellungen öffnen",
					action: { openSettings() })
			} else if let home = store.home, home.configured {
				TimelineView(.periodic(from: .now, by: 60)) { context in
					horizon(home, now: context.date)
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
					.controlSize(.small)
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.accessibilityLabel("Einträge werden geladen")
			}
		}
		.task {
			if store.home == nil && !store.homeBusy { await store.loadHome() }
		}
	}

	// MARK: – Aufbau

	private func horizon(_ home: MainEventsResponse, now: Date) -> some View {
		let today = Fmt.dayKey(home.todayKey) ?? Calendar.current.startOfDay(for: now)
		let current = (0..<3).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
		let currentKeys = current.map(Fmt.dayKeyFormatter.string)
		let groups = Dictionary(grouping: home.panels.flatMap(\.days), by: \.dayKey).mapValues { days in
			days.flatMap(\.events).filter(isOpenEntry)
		}
		let visible = groups.mapValues { $0.filter { nav.isIncluded($0.calendarId) } }.filter { !$0.value.isEmpty }
		func days(_ keys: [String]) -> [Day] {
			keys.compactMap { key in
				Fmt.dayKey(key).map { Day(key: key, date: $0, events: sorted(visible[key] ?? [])) }
			}
		}
		let past = days(visible.keys.filter { $0 < home.todayKey }.sorted(by: >))
		let future = days(visible.keys.filter { $0 > (currentKeys.last ?? home.todayKey) }.sorted())
		let filteredEmpty = visible.isEmpty && groups.values.contains { !$0.isEmpty }

		return VStack(alignment: .leading, spacing: 0) {
			ZStack(alignment: .leading) {
				ForEach(nav.pager.visible, id: \.self) { index in
					title(index, home: home, today: today)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.overlay(alignment: .trailing) { neighbours }
			.padding(.top, 116)
			.padding(.bottom, DS.Space.md)

			ZStack {
				ForEach(nav.pager.visible, id: \.self) { index in
					page(index) {
						status(home)
						if filteredEmpty {
							notice("Keine Einträge in den ausgewählten Kalendern.") {
								Button("Filter zurücksetzen") { nav.hiddenCalendars.removeAll() }
							}
							.periodFlight(nav.pager, index: index)
						} else {
							switch MacNavigation.Period.allCases[index] {
							case .past: dayGrid(past, index: index, empty: "In diesem Zeitraum gibt es keine Einträge.")
							case .now: currentDays(days(currentKeys), index: index, now: now)
							case .future: dayGrid(future, index: index, empty: "Danach ist noch nichts geplant.")
							}
						}
					}
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			// Bis an den Fensterrand, damit Einträge dort und nicht davor verschwinden.
			.padding(.horizontal, -DS.pageInset)
			.background { measure { metrics.frame = $0 } }
			// Lange Listen laufen vor der Eingabezeile weich aus.
			.mask {
				VStack(spacing: 0) {
					Color.black
					LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
						.frame(height: DS.Space.lg)
				}
			}

			EntryComposer()
				.padding(.top, DS.Space.sm)
				.padding(.bottom, 28)
		}
		.padding(.horizontal, DS.pageInset)
		.coordinateSpace(.named(Self.space))
		.background { PeriodScrollCatcher(pager: nav.pager, metrics: metrics) }
		.clipped()
		.onExitCommand { nav.period = .now }
	}

	private func page(_ index: Int, @ViewBuilder content: () -> some View) -> some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.lg, content: content)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, DS.pageInset)
				.padding(.bottom, DS.Space.lg)
				.background { measure { metrics.contents[index] = $0 } }
		}
		.scrollBounceBehavior(.basedOnSize)
	}

	private func measure(_ update: @escaping (CGRect) -> Void) -> some View {
		GeometryReader { geometry in
			Color.clear.onChange(of: geometry.frame(in: .named(Self.space)), initial: true) { _, frame in
				update(frame)
			}
		}
	}

	private func title(_ index: Int, home: MainEventsResponse, today: Date) -> some View {
		let period = MacNavigation.Period.allCases[index]
		return HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
			Text("\(period.rawValue).")
				.font(DS.Typo.display)
				.tracking(-1.2)
				.foregroundStyle(DS.textPrimary)
				.accessibilityAddTraits(.isHeader)
			Text(period == .now ? dateLabel(today, weekday: true)
			     : home.panels.first { $0.id == period.panelID }?.subtitle ?? "")
				.font(DS.Typo.displayAccent)
				.foregroundStyle(DS.accent)
				.periodAccentFade(nav.pager, index: index)
		}
		.lineLimit(1)
		.periodTitleFlight(nav.pager, index: index)
	}

	/// Pfeile zu den Nachbarn. Ihre Namen erscheinen erst unter dem Mauszeiger.
	private var neighbours: some View {
		HStack(spacing: DS.Space.xxs) {
			neighbour(nav.pager.goal - 1, icon: "chevron.left", leading: true)
			neighbour(nav.pager.goal + 1, icon: "chevron.right", leading: false)
		}
		.onHover { naming = $0 }
		.animation(.easeOut(duration: 0.2), value: naming)
		// Der Pfeil selbst steht bündig mit dem Inhalt.
		.padding(.trailing, -DS.Space.sm)
	}

	@ViewBuilder
	private func neighbour(_ index: Int, icon: String, leading: Bool) -> some View {
		let periods = MacNavigation.Period.allCases
		if periods.indices.contains(index) {
			Button {
				nav.period = periods[index]
			} label: {
				HStack(spacing: 6) {
					if leading { Image(systemName: icon) }
					if naming { Text(periods[index].rawValue).transition(.opacity) }
					if !leading { Image(systemName: icon) }
				}
				.font(.system(size: 14))
				.foregroundStyle(naming ? DS.textSecondary : DS.textTertiary)
				.frame(minWidth: 14, minHeight: 20)
			}
			.ghostButton()
			.help(periods[index].rawValue)
			.accessibilityLabel(periods[index].rawValue)
			.accessibilityIdentifier("period.\(periods[index].rawValue)")
		} else {
			Color.clear.frame(width: 30, height: 32)
		}
	}

	// MARK: – Tage

	private func currentDays(_ days: [Day], index: Int, now: Date) -> some View {
		let nowMs = Int(now.timeIntervalSince1970 * 1000)
		return WeightedColumns(weights: [1.35, 1, 1], spacing: 36) {
			ForEach(Array(days.enumerated()), id: \.element.id) { column, day in
				let name = column == 0 ? "Heute" : column == 1 ? "Morgen" : weekday(day.date)
				dayColumn(name, day: day, index: index, column: column,
				          emphasized: column == 0, endedBefore: column == 0 ? nowMs : nil)
			}
		}
	}

	@ViewBuilder
	private func dayGrid(_ days: [Day], index: Int, empty: String) -> some View {
		if days.isEmpty {
			Text(empty).foregroundStyle(DS.textSecondary).periodFlight(nav.pager, index: index)
		} else {
			LazyVGrid(
				columns: [GridItem(.adaptive(minimum: 230), spacing: 36, alignment: .top)],
				alignment: .leading, spacing: DS.Space.xl
			) {
				ForEach(Array(days.enumerated()), id: \.element.id) { number, day in
					dayColumn("\(weekday(day.date)), \(dateLabel(day.date, weekday: false))", day: day,
					          index: index, column: number % 3)
				}
			}
		}
	}

	private func dayColumn(_ name: String, day: Day, index: Int, column: Int,
	                       emphasized: Bool = false, endedBefore: Int? = nil) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(name)
				.font(.system(size: 15, weight: .medium))
				.foregroundStyle(emphasized ? DS.textPrimary : DS.textSecondary)
				.accessibilityAddTraits(.isHeader)
				.padding(.bottom, DS.Space.xs)
				.periodFlight(nav.pager, index: index, column: column)
			if day.events.isEmpty {
				Text("Nichts geplant")
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textTertiary)
					.frame(height: 36)
					.periodFlight(nav.pager, index: index, column: column, row: 1)
			}
			ForEach(Array(day.events.enumerated()), id: \.element.id) { row, event in
				EventRowView(
					event: event,
					onToggle: { await store.toggleTask(event) },
					onSelect: { nav.showDetail(event) },
					isPast: event.kind != "task" && !event.allDay && endedBefore.map { event.endMs < $0 } == true)
					.periodFlight(nav.pager, index: index, column: column, row: row + 1)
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

	private func isOpenEntry(_ event: EventItem) -> Bool {
		event.kind != "task" || event.completed != true
	}

	// MARK: – Hinweise

	@ViewBuilder
	private func status(_ home: MainEventsResponse) -> some View {
		if store.offline {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: "wifi.slash").foregroundStyle(DS.warning)
				Text(store.lastSync.map {
					"Offline, Stand vom \($0.formatted(date: .abbreviated, time: .shortened))"
				} ?? "Offline")
					.accessibilityIdentifier("home.lastSync")
				Spacer()
				Button("Erneut versuchen", action: reload).controlSize(.small)
			}
			.font(.callout)
			.foregroundStyle(DS.textSecondary)
		} else if let error = store.homeError ?? home.error {
			ErrorBanner(message: error, retry: reload)
		}
	}

	private func notice<Action: View>(_ message: String, @ViewBuilder action: () -> Action) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text(message).foregroundStyle(DS.textSecondary)
			action().controlSize(.small)
		}
	}

	private func reload() {
		Task { await store.loadHome() }
	}

	private func weekday(_ date: Date) -> String {
		date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_DE")))
	}

	private func dateLabel(_ date: Date, weekday: Bool) -> String {
		var style = Date.FormatStyle.dateTime.day().month(.wide)
		if weekday { style = style.weekday(.wide) }
		return date.formatted(style.locale(Locale(identifier: "de_DE")))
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
