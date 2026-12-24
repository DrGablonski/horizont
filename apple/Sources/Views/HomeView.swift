import HorizontKit
import SwiftUI

/// Startseite: Vergangenheit, Jetzt und Zukunft liegen übereinander wie die
/// Landschaft dahinter. Sichtbar ist immer ein Zeitraum, die Zeilen am oberen
/// und unteren Rand führen zum früheren und späteren.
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
			Group {
				switch nav.period {
				case .past: Color.clear
				case .now: edge(.past, count: entryCount(past), icon: "chevron.up")
				case .future: edge(.now, icon: "chevron.up")
				}
			}
			.frame(height: 44)
			.padding(.top, DS.Space.sm)

			title(home, today: today)
				.padding(.top, 64)
				.padding(.bottom, DS.Space.md)

			ScrollView {
				VStack(alignment: .leading, spacing: DS.Space.lg) {
					status(home)
					if filteredEmpty {
						notice("Keine Einträge in den ausgewählten Kalendern.") {
							Button("Filter zurücksetzen") { nav.hiddenCalendars.removeAll() }
						}
					} else {
						switch nav.period {
						case .past: dayGrid(past, empty: "In diesem Zeitraum gibt es keine Einträge.")
						case .now: currentDays(days(currentKeys), now: now)
						case .future: dayGrid(future, empty: "Danach ist noch nichts geplant.")
						}
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.bottom, DS.Space.lg)
			}
			.id(nav.period)
			.scrollBounceBehavior(.basedOnSize)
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

			Group {
				switch nav.period {
				case .past: edge(.now, icon: "chevron.down")
				case .now: edge(.future, count: entryCount(future), icon: "chevron.down")
				case .future: Color.clear
				}
			}
			.frame(height: 44)
			.padding(.vertical, DS.Space.sm)
		}
		.padding(.horizontal, 44)
		.onExitCommand { nav.period = .now }
	}

	private func title(_ home: MainEventsResponse, today: Date) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
			Text("\(nav.period.rawValue).")
				.font(DS.Typo.display)
				.tracking(-1.2)
				.foregroundStyle(DS.textPrimary)
				.accessibilityAddTraits(.isHeader)
			Text(nav.period == .now ? dateLabel(today, weekday: true)
			     : home.panels.first { $0.id == nav.period.panelID }?.subtitle ?? "")
				.font(DS.Typo.displayAccent)
				.foregroundStyle(DS.accent)
				.lineLimit(1)
		}
	}

	/// Zeile am Rand, die einen Zeitraum weiter nach oben oder unten führt.
	private func edge(_ period: MacNavigation.Period, count: Int? = nil, icon: String) -> some View {
		Button {
			nav.period = period
		} label: {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: icon).font(.caption.weight(.semibold))
				Text(period.rawValue)
				if let count {
					Text(count, format: .number)
						.font(.callout.monospacedDigit())
						.foregroundStyle(DS.textTertiary)
						.accessibilityLabel(count == 1 ? "1 Eintrag" : "\(count) Einträge")
				}
			}
			.font(.system(size: 15))
			.foregroundStyle(DS.textSecondary)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityIdentifier("period.\(period.rawValue)")
	}

	// MARK: – Tage

	private func currentDays(_ days: [Day], now: Date) -> some View {
		let nowMs = Int(now.timeIntervalSince1970 * 1000)
		return WeightedColumns(weights: [1.35, 1, 1], spacing: 36) {
			ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
				let name = index == 0 ? "Heute" : index == 1 ? "Morgen" : weekday(day.date)
				dayColumn(name, day: day, emphasized: index == 0, endedBefore: index == 0 ? nowMs : nil)
			}
		}
	}

	@ViewBuilder
	private func dayGrid(_ days: [Day], empty: String) -> some View {
		if days.isEmpty {
			Text(empty).foregroundStyle(DS.textSecondary)
		} else {
			LazyVGrid(
				columns: [GridItem(.adaptive(minimum: 230), spacing: 36, alignment: .top)],
				alignment: .leading, spacing: DS.Space.xl
			) {
				ForEach(days) { day in
					dayColumn("\(weekday(day.date)), \(dateLabel(day.date, weekday: false))", day: day)
				}
			}
		}
	}

	private func dayColumn(_ name: String, day: Day, emphasized: Bool = false, endedBefore: Int? = nil) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(name)
				.font(.system(size: 15, weight: .medium))
				.foregroundStyle(emphasized ? DS.textPrimary : DS.textSecondary)
				.accessibilityAddTraits(.isHeader)
				.padding(.bottom, DS.Space.xs)
			if day.events.isEmpty {
				Text("Nichts geplant")
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textTertiary)
					.frame(height: 36)
			}
			ForEach(day.events) { event in
				EventRowView(
					event: event,
					onToggle: { await store.toggleTask(event) },
					onSelect: { nav.showDetail(event) },
					isPast: event.kind != "task" && !event.allDay && endedBefore.map { event.endMs < $0 } == true)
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

	private func entryCount(_ days: [Day]) -> Int { days.reduce(0) { $0 + $1.events.count } }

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
