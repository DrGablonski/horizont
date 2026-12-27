import HorizontKit
import SwiftUI

/// Kalender: jede Seite ist ein Monat oder eine Woche samt dem gewählten Tag.
/// Geblättert wird wie auf der Startseite.
struct ArchiveView: View {
	private struct Request: Equatable {
		let months: [String]
		let reloadID: Int
		let revision: Int
		let retryID: Int
	}

	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	/// Geladene Monate bleiben stehen, damit Blättern und Abhaken nicht flackern.
	@State private var months: [String: ArchiveMonth] = [:]
	@State private var failures: [String: String] = [:]
	@State private var retryID = 0
	@State private var metrics = PeriodListMetrics()

	private static let space = "calendar"

	private var pager: PeriodPager { nav.calendarPager }

	var body: some View {
		let shown = monthKeys(nav.date)
		let request = Request(months: shown, reloadID: nav.reloadID, revision: store.revision, retryID: retryID)
		VStack(alignment: .leading, spacing: 0) {
			PagedTitle(pager: pager) { calendarPageTitle(nav.calendarDay(at: $0), weekly: nav.weekly) } controls: {
				CalendarControls()
			}
			if let error = problem(shown) {
				ErrorBanner(message: error) { retryID += 1 }
					.padding(.bottom, DS.Space.md)
			}
			GeometryReader { geometry in
				ZStack(alignment: .topLeading) {
					ForEach(pager.visible, id: \.self) { index in
						page(index, width: geometry.size.width)
					}
				}
			}
			EntryComposer().composerPlacement()
		}
		.padding(.horizontal, DS.pageInset)
		.coordinateSpace(.named(Self.space))
		.background { PeriodScrollCatcher(pager: pager, metrics: metrics) }
		.clipped()
		.task(id: request) { await load(request) }
	}

	private func page(_ index: Int, width: CGFloat) -> some View {
		let date = nav.calendarDay(at: index)
		let keys = monthKeys(date)
		let entries = entries(keys)
		return HStack(alignment: .top, spacing: 36) {
			CalendarGrid(index: index, date: date, weekly: nav.weekly, entries: entries)
				// Zahlen und Zeichen stehen bündig unter der Überschrift.
				.padding(.leading, -DS.Space.xs)
			dayPane(index, date: date, events: entries[Fmt.dayKeyFormatter.string(from: date)] ?? [], keys: keys)
				.frame(width: min(320, width * 0.3))
		}
	}

	// MARK: – Gewählter Tag

	private func dayPane(_ index: Int, date: Date, events: [EventItem], keys: [String]) -> some View {
		let today = Calendar.current.isDateInToday(date)
		let dayKey = Fmt.dayKeyFormatter.string(from: date)
		return VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(dayHeading(date, today: today))
				.font(.system(size: 15, weight: .medium))
				.foregroundStyle(DS.textPrimary)
				.accessibilityAddTraits(.isHeader)
				.periodFlight(pager, index: index, column: 2)
			if !events.isEmpty {
				ScrollViewReader { proxy in
					ScrollView {
						TimelineView(.periodic(from: .now, by: 60)) { context in
							VStack(spacing: 0) {
								ForEach(Array(events.enumerated()), id: \.element.id) { row, event in
									CalendarEventRow(event: event, slot: MacNavigation.slot(dayKey, event),
									                 endedBefore: today ? context.date : nil)
										.periodFlight(pager, index: index, column: 2, row: row + 1)
								}
							}
							.padding(.bottom, DS.Space.lg)
						}
						// Platz für die Haken, die links leicht überstehen.
						.padding(.leading, DS.Space.xs)
						.onFrame(in: Self.space) { metrics.contents[index] = $0 }
					}
					.scrollBounceBehavior(.basedOnSize)
					// Einträge fliegen über die Spalte hinaus, oben und unten schneidet die Maske.
					.scrollClipDisabled()
					.padding(.leading, -DS.Space.xs)
					.onFrame(in: Self.space) { metrics.frame = $0 }
					.fadingBottom(overflow: 2000)
					.revealsEditor(proxy)
				}
				.id(dayKey)
			} else {
				Text(emptyMessage(keys))
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textTertiary)
					.frame(minHeight: 36)
					.periodFlight(pager, index: index, column: 2, row: 1)
					// Ohne Liste blättert jeder Wischer.
					.onAppear { metrics.contents[index] = nil }
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
	}

	private func dayHeading(_ date: Date, today: Bool) -> String {
		let day = Date.FormatStyle.dateTime.day().month(.wide).locale(CalendarGrid.locale)
		return today ? "Heute, " + date.formatted(day) : date.formatted(day.weekday(.wide))
	}

	private func emptyMessage(_ keys: [String]) -> String {
		if keys.contains(where: { months[$0]?.configured == false }) { return "Kein Kalender eingerichtet." }
		if problem(keys) != nil { return "Einträge für diesen Tag sind möglicherweise unvollständig." }
		return keys.allSatisfy { months[$0] != nil } ? "Nichts geplant" : "Kalender wird geladen …"
	}

	// MARK: – Daten

	/// Monate, die eine Seite braucht. Wochen reichen manchmal in zwei.
	private func monthKeys(_ date: Date) -> [String] {
		guard nav.weekly, let week = CalendarGrid.calendar.dateInterval(of: .weekOfYear, for: date),
		      let sunday = CalendarGrid.calendar.date(byAdding: .day, value: 6, to: week.start) else {
			return [Fmt.monthKey(date)]
		}
		let keys = [Fmt.monthKey(week.start), Fmt.monthKey(sunday)]
		return keys[0] == keys[1] ? [keys[0]] : keys
	}

	private func entries(_ keys: [String]) -> [String: [EventItem]] {
		var days: [String: [EventItem]] = [:]
		for key in keys {
			for group in months[key]?.days ?? [] where group.dayKey.hasPrefix(key) {
				days[group.dayKey] = group.events.filter { nav.isIncluded($0.calendarId) }
			}
		}
		return days
	}

	private func problem(_ keys: [String]) -> String? {
		keys.lazy.compactMap { failures[$0] ?? months[$0]?.error }.first
	}

	private func load(_ request: Request) async {
		for key in request.months {
			do {
				let month = try await store.calendarMonth(key)
				guard month.monthKey == key else { throw APIError.decoding }
				try Task.checkCancellation()
				months[key] = month
				failures[key] = nil
			} catch {
				guard !Task.isCancelled else { return }
				failures[key] = error.localizedDescription
			}
		}
		// Nachbarn vorab, damit beim Blättern schon Einträge da sind.
		for page in [pager.goal + 1, pager.goal - 1] {
			for key in monthKeys(nav.calendarDay(at: page)) where months[key] == nil {
				guard let month = try? await store.calendarMonth(key), month.monthKey == key,
				      !Task.isCancelled else { return }
				months[key] = month
			}
		}
	}
}

struct CalendarEventRow: View {
	let event: EventItem
	let slot: String
	var dateText: String? = nil
	/// Termine, die vor diesem Zeitpunkt endeten, treten zurück.
	var endedBefore: Date? = nil

	private var isPast: Bool {
		guard let endedBefore, event.kind != "task", !event.allDay else { return false }
		return EventItem.itemDate(event.endMs) < endedBefore
	}

	var body: some View {
		EventRowView(event: event, slot: slot, isPast: isPast, dateText: dateText)
	}
}
