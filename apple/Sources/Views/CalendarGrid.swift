import HorizontKit
import SwiftUI

/// Bedienelemente neben der Überschrift: Heute, Ansicht, Datum und Blättern.
struct CalendarControls: View {
	@Environment(MacNavigation.self) private var nav

	var body: some View {
		HStack(spacing: DS.Space.md) {
			if !nav.calendarShows(.now) {
				Button("Heute") { nav.show(.now) }
					.ghostButton()
					.foregroundStyle(DS.accent)
			}
			HStack(spacing: 0) {
				mode("Woche", weekly: true)
				mode("Monat", weekly: false)
			}
			HStack(spacing: DS.Space.xxs) {
				DateJumpButton()
				PageArrows(pager: nav.calendarPager, showsNames: false) { index in
					let next = index > nav.calendarPager.goal
					return nav.weekly ? (next ? "Nächste Woche" : "Vorherige Woche")
						: (next ? "Nächster Monat" : "Vorheriger Monat")
				}
			}
		}
	}

	/// Gleiche Auszeichnung wie die Reiter in der Titelleiste.
	private func mode(_ title: String, weekly: Bool) -> some View {
		let selected = nav.weekly == weekly
		return Button { nav.weekly = weekly } label: {
			Text(title)
				.font(.system(size: 14, weight: selected ? .semibold : .regular))
				.foregroundStyle(selected ? DS.textPrimary : DS.textSecondary)
		}
		.ghostButton()
		.accessibilityAddTraits(selected ? .isSelected : [])
	}
}

/// „Dezember.“ oder „21.–27. Dezember.“, über Monatsgrenzen „30. Nov. – 6. Dez.“.
func calendarPageTitle(_ date: Date, weekly: Bool) -> PageTitle {
	let calendar = CalendarGrid.calendar
	let year = calendar.component(.year, from: date)
	guard weekly,
	      let monday = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
	      let sunday = calendar.date(byAdding: .day, value: 6, to: monday) else {
		return PageTitle(title: date.formatted(.dateTime.month(.wide).locale(CalendarGrid.locale)) + ".", accent: "\(year)")
	}
	if calendar.isDate(monday, equalTo: sunday, toGranularity: .month) {
		let end = sunday.formatted(.dateTime.day().month(.wide).locale(CalendarGrid.locale))
		return PageTitle(title: "\(calendar.component(.day, from: monday)).–\(end).", accent: "\(year)")
	}
	let short = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(CalendarGrid.locale)
	let end = sunday.formatted(short)
	let years = [monday, sunday].map { calendar.component(.year, from: $0) }
	return PageTitle(title: "\(monday.formatted(short)) – \(end)" + (end.hasSuffix(".") ? "" : "."),
	                 accent: years[0] == years[1] ? "\(years[0])" : "\(years[0])/\(years[1])")
}

/// Tage als ruhiges Raster, nur feine Linien trennen die Wochen.
struct CalendarGrid: View {
	@Environment(MacNavigation.self) private var nav
	/// Seite im Kalender, `date` ist der dort gewählte Tag.
	let index: Int
	let date: Date
	let weekly: Bool
	let entries: [String: [EventItem]]

	static let locale = Locale(identifier: "de_DE")
	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.firstWeekday = 2
		calendar.minimumDaysInFirstWeek = 4
		return calendar
	}()

	private static let lineHeight: CGFloat = 15
	private static let numberSize: CGFloat = 22
	private static let minRowHeight: CGFloat = 38

	private var calendar: Calendar { Self.calendar }

	var body: some View {
		let weeks = gridWeeks
		let rows = CGFloat(max(weeks.count, 1))
		VStack(spacing: DS.Space.xs) {
			HStack(spacing: DS.Space.xs) {
				ForEach(Fmt.weekdayHeaders, id: \.self) { weekday in
					Text(weekday)
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
						.fixedSize()
						// Mittig über den Tageszahlen.
						.frame(width: Self.numberSize)
						.padding(.leading, DS.Space.xs)
						.frame(maxWidth: .infinity, alignment: .leading)
				}
			}
			// Die Wochentage gelten für jede Seite und bleiben stehen.
			.opacity(index == nav.calendarPager.goal ? 1 : 0)
			GeometryReader { geometry in
				let rowHeight = max(Self.minRowHeight, geometry.size.height / rows)
				VStack(spacing: 0) {
					ForEach(Array(weeks.enumerated()), id: \.element) { row, week in
						HStack(spacing: DS.Space.xs) {
							ForEach(week, id: \.self) { day in
								dayCell(day, height: rowHeight - 2 * DS.Space.xs)
							}
						}
						.frame(height: rowHeight)
						.overlay(alignment: .top) {
							if row > 0 {
								DS.border.frame(height: 1)
							}
						}
						.periodFlight(nav.calendarPager, index: index, row: row)
					}
				}
			}
			.frame(minHeight: rows * Self.minRowHeight)
		}
	}

	private var gridWeeks: [[Date]] {
		guard let interval = calendar.dateInterval(of: weekly ? .weekOfYear : .month, for: date),
		      let firstWeek = calendar.dateInterval(of: .weekOfYear, for: interval.start) else { return [] }
		let end: Date
		if weekly {
			end = interval.end
		} else {
			guard let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end),
			      let lastWeek = calendar.dateInterval(of: .weekOfYear, for: lastDay) else { return [] }
			end = lastWeek.end
		}

		// Ganze Wochen aus Kalendertagen bilden, auch bei Zeitumstellungen.
		var days: [Date] = []
		var day = firstWeek.start
		while day < end {
			days.append(day)
			guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
			day = next
		}
		return stride(from: 0, to: days.count, by: 7).map { start in
			Array(days[start..<min(start + 7, days.count)])
		}
	}

	static func dayTitle(_ date: Date) -> String {
		date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(locale))
	}

	private func dayCell(_ day: Date, height: CGFloat) -> some View {
		let inPeriod = weekly || calendar.isDate(day, equalTo: date, toGranularity: .month)
		// Tage außerhalb des Monats zeigen nur die Zahl.
		let events = inPeriod ? entries[Fmt.dayKeyFormatter.string(from: day)] ?? [] : []
		let count = events.count
		let today = calendar.isDateInToday(day)
		let selected = calendar.isDate(day, inSameDayAs: date)
		let shape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
		// Platz unter der Tageszahl, abzüglich Innenabstand.
		let lines = max(0, Int((height - 2 * DS.Space.xs - Self.numberSize - DS.Space.xxs) / Self.lineHeight))

		return Button {
			nav.show(day)
		} label: {
			VStack(alignment: .leading, spacing: DS.Space.xxs) {
				HStack(spacing: DS.Space.xs) {
					dayNumber(day, today: today, muted: !inPeriod)
					// Bei sehr wenig Höhe stehen nur die Zeichen neben der Zahl.
					if lines == 0 {
						ForEach(events.prefix(3)) { mark($0) }
					}
				}
				if lines > 0 { entryList(events, lines: lines) }
			}
			.padding(DS.Space.xs)
			.frame(maxWidth: .infinity, alignment: .leading)
			.frame(height: height, alignment: .top)
			.clipped()
			.background(selected ? DS.tintSoft : Color.clear, in: shape)
			.contentShape(shape)
		}
		.buttonStyle(HoverableRowStyle())
		.accessibilityLabel(Self.dayTitle(day) + (today ? ", heute" : ""))
		.accessibilityValue(!inPeriod ? "" : count == 1 ? "1 Eintrag" : "\(count) Einträge")
		.accessibilityAddTraits(selected ? .isSelected : [])
	}

	private func dayNumber(_ day: Date, today: Bool, muted: Bool) -> some View {
		Text("\(calendar.component(.day, from: day))")
			.font(.callout.monospacedDigit().weight(today ? .semibold : .regular))
			.foregroundStyle(today ? DS.onAccent : muted ? DS.textTertiary : DS.textPrimary)
			.frame(width: Self.numberSize, height: Self.numberSize)
			.background(today ? DS.accent : Color.clear, in: Circle())
	}

	private func entryList(_ events: [EventItem], lines: Int) -> some View {
		// Passt nicht alles, belegt „+N weitere“ die letzte Zeile.
		let shown = events.count <= lines ? events.count : max(0, lines - 1)
		return VStack(alignment: .leading, spacing: 0) {
			ForEach(events.prefix(shown)) { event in
				let done = isDone(event)
				HStack(spacing: DS.Space.xs) {
					mark(event)
					Text(event.summary)
						.strikethrough(done)
						.font(.caption2)
						.foregroundStyle(done ? DS.textTertiary : DS.textPrimary)
						.lineLimit(1)
						.truncationMode(.tail)
				}
				.frame(height: Self.lineHeight)
			}
			if events.count > shown {
				Text("+\(events.count - shown) weitere")
					.font(.caption2)
					.foregroundStyle(DS.textSecondary)
					.lineLimit(1)
					.frame(height: Self.lineHeight)
			}
		}
		.accessibilityHidden(true)
	}

	/// Termine als Punkt, Aufgaben als offener Ring.
	private func mark(_ event: EventItem) -> some View {
		let color = Color(hex: event.calendarColor)
		return Group {
			if event.kind == "task" {
				Circle().strokeBorder(color, lineWidth: 1.5).opacity(isDone(event) ? 0.5 : 1)
			} else {
				Circle().fill(color).padding(0.5)
			}
		}
		.frame(width: 7, height: 7)
	}

	private func isDone(_ event: EventItem) -> Bool {
		event.kind == "task" && event.itemCompleted
	}
}

/// Sprung zu einem beliebigen Datum über ein Popover.
private struct DateJumpButton: View {
	@Environment(MacNavigation.self) private var nav
	@State private var presented = false

	var body: some View {
		Button {
			presented = true
		} label: {
			Image(systemName: "calendar.badge.clock").frame(minHeight: 20)
		}
		.ghostButton()
		.accessibilityLabel("Datum wählen")
		.help("Datum wählen")
		.popover(isPresented: $presented) {
			DatePicker("Datum wählen", selection: Binding {
				nav.date
			} set: { date in
				nav.show(date)
				presented = false
			}, displayedComponents: .date)
				.datePickerStyle(.graphical)
				.labelsHidden()
				.padding(DS.Space.md)
				.environment(\.calendar, CalendarGrid.calendar)
				.environment(\.locale, CalendarGrid.locale)
		}
	}
}
