#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Kalender: jede Seite ist ein Monat oder eine Woche samt dem gewählten Tag.
/// Breit steht der Tag rechts daneben, schmal darunter.
struct CalendarPage: View {
	private struct Request: Equatable {
		let months: [String]
		let reloadID: Int
		let revision: Int
		let retryID: Int
	}

	let store: any HorizonStore
	@Environment(HorizonNavigation.self) private var nav
	@Environment(\.horizontalSizeClass) private var horizontal
	/// Geladene Monate bleiben stehen, damit Blättern und Abhaken nicht flackern.
	@State private var months: [String: ArchiveMonth] = [:]
	@State private var failures: [String: String] = [:]
	@State private var retryID = 0

	private var pager: PeriodPager { nav.calendarPager }
	private var inset: CGFloat { DS.pageInset(horizontal) }

	var body: some View {
		let shown = monthKeys(nav.date)
		let request = Request(months: shown, reloadID: nav.reloadID, revision: store.revision, retryID: retryID)
		GeometryReader { geometry in
			let wide = geometry.size.width >= 700
			VStack(alignment: .leading, spacing: 0) {
				PagedTitle(pager: pager) { calendarPageTitle(nav.calendarDay(at: $0), weekly: nav.weekly) } controls: {
					if wide { CalendarControls(wide: true) }
				}
				.padding(.horizontal, inset)
				if !wide {
					CalendarControls(wide: false)
						.padding(.horizontal, inset)
						.padding(.bottom, DS.Space.sm)
				}
				if let error = problem(shown) {
					ErrorBanner(message: error) { retryID += 1 }
						.padding(.horizontal, inset)
						.padding(.bottom, DS.Space.md)
				}
				PeriodPages(pager: pager) { index in
					if wide {
						columns(index, width: geometry.size.width)
					} else {
						stacked(index)
					}
				}
				.fadingBottom(overflow: inset)
				HorizonComposer(store: store)
			}
			.periodSwipe(pager)
		}
		.task(id: request) { await load(request) }
	}

	// MARK: – Seiten

	private func columns(_ index: Int, width: CGFloat) -> some View {
		let date = nav.calendarDay(at: index)
		let keys = monthKeys(date)
		let entries = entries(keys)
		return HStack(alignment: .top, spacing: 36) {
			CalendarGrid(index: index, date: date, weekly: nav.weekly, entries: entries, detailed: true)
				// Zahlen und Zeichen stehen bündig unter der Überschrift.
				.padding(.leading, -DS.Space.xs)
				.padding(.bottom, DS.Space.sm)
			// Rand im Rollbereich, sonst schneidet er die aufgeklappte Kachel an.
			scrolling(index) {
				dayList(index, column: 2, date: date,
				        events: entries[Fmt.dayKeyFormatter.string(from: date)] ?? [], keys: keys)
					.padding(.horizontal, DS.Space.md)
			}
			.frame(width: min(320, width * 0.3) + 2 * DS.Space.md)
			.padding(.horizontal, -DS.Space.md)
		}
		.padding(.horizontal, inset)
	}

	private func stacked(_ index: Int) -> some View {
		let date = nav.calendarDay(at: index)
		let keys = monthKeys(date)
		let entries = entries(keys)
		return scrolling(index) {
			VStack(alignment: .leading, spacing: DS.Space.md) {
				CalendarGrid(index: index, date: date, weekly: nav.weekly, entries: entries,
				             detailed: false, rowHeight: 52)
				Rectangle().fill(DS.border).frame(height: 1)
					.periodFlight(pager, index: index)
				dayList(index, column: 0, date: date,
				        events: entries[Fmt.dayKeyFormatter.string(from: date)] ?? [], keys: keys)
			}
			.padding(.horizontal, inset)
		}
	}

	private func scrolling(_ index: Int, @ViewBuilder content: () -> some View) -> some View {
		let inner = content()
		return ScrollViewReader { proxy in
			ScrollView {
				inner
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.bottom, DS.Space.lg)
			}
			.scrollDismissesKeyboard(.interactively)
			.refreshable {
				retryID += 1
				await store.refresh()
			}
			.accessibilityIdentifier("calendar.page")
			.revealsEditor(proxy)
		}
	}

	// MARK: – Gewählter Tag

	private func dayList(_ index: Int, column: Int, date: Date, events: [EventItem], keys: [String]) -> some View {
		let today = Calendar.current.isDateInToday(date)
		let dayKey = Fmt.dayKeyFormatter.string(from: date)
		let columns = column + 1
		return VStack(alignment: .leading, spacing: 0) {
			DayHeading(dayHeading(date, today: today), emphasized: true)
				.periodFlight(pager, index: index, column: column, columns: columns)
			if events.isEmpty {
				Text(emptyMessage(keys))
					.font(DS.Typo.entry)
					.foregroundStyle(DS.textTertiary)
					.frame(minHeight: 36)
					.periodFlight(pager, index: index, column: column, columns: columns, row: 1)
			} else {
				TimelineView(.periodic(from: .now, by: 60)) { context in
					VStack(spacing: 0) {
						ForEach(Array(events.enumerated()), id: \.element.id) { row, event in
							EntryRow(event: event, slot: EntryEditing.slot(dayKey, event),
							         isPast: today && event.kind != "task" && !event.allDay
							         	&& EventItem.itemDate(event.endMs) < context.date)
								.periodFlight(pager, index: index, column: column, columns: columns, row: row + 1)
						}
					}
				}
				// Platz für die Haken, die links leicht überstehen.
				.padding(.leading, column > 0 ? DS.Space.xs : 0)
			}
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}

	private func dayHeading(_ date: Date, today: Bool) -> String {
		let day = Date.FormatStyle.dateTime.day().month(.wide).locale(Fmt.german)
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

/// Heute, Ansicht, Datum und Blättern: breit neben der Überschrift, schmal
/// darunter.
private struct CalendarControls: View {
	let wide: Bool
	@Environment(HorizonNavigation.self) private var nav
	@State private var picksDate = false

	var body: some View {
		HStack(spacing: wide ? DS.Space.md : DS.Space.sm) {
			if wide { today }
			modes
			if !wide {
				today
				Spacer(minLength: 0)
			}
			HStack(spacing: 0) {
				Button {
					picksDate = true
				} label: {
					Image(systemName: "calendar.badge.clock")
						.frame(width: DS.touchTarget, height: DS.touchTarget)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.hoverEffect(.highlight)
				.accessibilityLabel("Datum wählen")
				.accessibilityIdentifier("calendar.date")
				.popover(isPresented: $picksDate) { datePicker }
				PageArrows(pager: nav.calendarPager) { index in
					let next = index > nav.calendarPager.goal
					return nav.weekly ? (next ? "Nächste Woche" : "Vorherige Woche")
						: (next ? "Nächster Monat" : "Vorheriger Monat")
				}
			}
		}
		.foregroundStyle(DS.textSecondary)
		// Die Bedienzeile bleibt eine Zeile.
		.dynamicTypeSize(...DynamicTypeSize.accessibility1)
	}

	@ViewBuilder private var today: some View {
		if !nav.calendarShows(.now) {
			Button("Heute") { nav.show(.now) }
				.buttonStyle(.plain)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(DS.accent)
				.lineLimit(1)
				.fixedSize()
				.frame(minWidth: DS.touchTarget, minHeight: DS.touchTarget)
				.accessibilityIdentifier("calendar.today")
		}
	}

	private var modes: some View {
		HStack(spacing: 0) {
			mode("Woche", weekly: true)
			mode("Monat", weekly: false)
		}
		.padding(.horizontal, 3)
		.background { Capsule().fill(DS.fillSubtle).padding(.vertical, 3) }
	}

	private func mode(_ title: String, weekly: Bool) -> some View {
		let selected = nav.weekly == weekly
		return Button {
			nav.weekly = weekly
		} label: {
			Text(title)
				.font(.subheadline.weight(selected ? .semibold : .regular))
				.foregroundStyle(selected ? DS.textPrimary : DS.textSecondary)
				.lineLimit(1)
				.fixedSize()
				.padding(.horizontal, DS.Space.md)
				.frame(minHeight: 32)
				.background(selected ? DS.fillSubtle : Color.clear, in: Capsule())
				.frame(minHeight: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(selected ? .isSelected : [])
		.accessibilityIdentifier("calendar.\(title)")
	}

	private var datePicker: some View {
		PickerSheet {
			DatePicker("Datum wählen", selection: Binding {
				nav.date
			} set: { date in
				nav.show(date)
				picksDate = false
			}, displayedComponents: .date)
				.datePickerStyle(.graphical)
				.labelsHidden()
				.environment(\.calendar, CalendarGrid.calendar)
				.environment(\.locale, Fmt.german)
		}
	}
}

/// „Dezember.“ oder „21.–27. Dezember.“, über Monatsgrenzen „30. Nov. – 6. Dez.“.
private func calendarPageTitle(_ date: Date, weekly: Bool) -> PageTitle {
	let calendar = CalendarGrid.calendar
	let year = calendar.component(.year, from: date)
	guard weekly,
	      let monday = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
	      let sunday = calendar.date(byAdding: .day, value: 6, to: monday) else {
		return PageTitle(date.formatted(.dateTime.month(.wide).locale(Fmt.german)) + ".", accent: "\(year)")
	}
	if calendar.isDate(monday, equalTo: sunday, toGranularity: .month) {
		let end = sunday.formatted(.dateTime.day().month(.wide).locale(Fmt.german))
		return PageTitle("\(calendar.component(.day, from: monday)).–\(end).", accent: "\(year)")
	}
	let short = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(Fmt.german)
	let end = sunday.formatted(short)
	let years = [monday, sunday].map { calendar.component(.year, from: $0) }
	return PageTitle("\(monday.formatted(short)) – \(end)" + (end.hasSuffix(".") ? "" : "."),
	                 accent: years[0] == years[1] ? "\(years[0])" : "\(years[0])/\(years[1])")
}
#endif
