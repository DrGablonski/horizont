#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Tage als ruhiges Raster, nur feine Linien trennen die Wochen.
struct CalendarGrid: View {
	/// Seite im Kalender, `date` ist der dort gewählte Tag.
	let index: Int
	let date: Date
	let weekly: Bool
	let entries: [String: [EventItem]]
	/// Mit Titeln in den Feldern; sonst nur Punkte und Ringe.
	let detailed: Bool
	/// Ohne Angabe füllt das Raster die Höhe.
	var rowHeight: CGFloat?

	@Environment(HorizonNavigation.self) private var nav

	static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.firstWeekday = 2
		calendar.minimumDaysInFirstWeek = 4
		return calendar
	}()

	private static let lineHeight: CGFloat = 15
	private static let numberSize: CGFloat = 26

	private var calendar: Calendar { Self.calendar }

	var body: some View {
		let weeks = gridWeeks
		VStack(spacing: DS.Space.xs) {
			HStack(spacing: DS.Space.xxs) {
				ForEach(Fmt.weekdayHeaders, id: \.self) { weekday in
					Text(weekday)
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
						.lineLimit(1)
						.minimumScaleFactor(0.6)
						.frame(width: detailed ? Self.numberSize : nil)
						.frame(maxWidth: .infinity, alignment: detailed ? .leading : .center)
						.padding(.leading, detailed ? DS.Space.xs : 0)
				}
			}
			.periodFlight(nav.calendarPager, index: index)
			.accessibilityHidden(true)
			if let rowHeight {
				rows(weeks, height: rowHeight)
			} else {
				GeometryReader { geometry in
					rows(weeks, height: max(48, geometry.size.height / CGFloat(max(weeks.count, 1))))
				}
			}
		}
		// Sieben Spalten haben keinen Platz für beliebig große Ziffern.
		.dynamicTypeSize(...DynamicTypeSize.xxLarge)
	}

	private func rows(_ weeks: [[Date]], height: CGFloat) -> some View {
		VStack(spacing: 0) {
			ForEach(Array(weeks.enumerated()), id: \.element) { row, week in
				HStack(spacing: DS.Space.xxs) {
					ForEach(week, id: \.self) { day in
						dayCell(day, height: height - DS.Space.xs)
					}
				}
				.frame(height: height)
				.overlay(alignment: .top) {
					if row > 0 { DS.border.frame(height: 1) }
				}
				.periodFlight(nav.calendarPager, index: index, row: row)
			}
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
		date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Fmt.german))
	}

	private func dayCell(_ day: Date, height: CGFloat) -> some View {
		let inPeriod = weekly || calendar.isDate(day, equalTo: date, toGranularity: .month)
		// Tage außerhalb des Monats zeigen nur die Zahl.
		let events = inPeriod ? entries[Fmt.dayKeyFormatter.string(from: day)] ?? [] : []
		let count = events.count
		let today = calendar.isDateInToday(day)
		let selected = calendar.isDate(day, inSameDayAs: date)
		let shape = RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
		// Platz unter der Tageszahl, abzüglich Innenabstand.
		let lines = max(0, Int((height - 2 * DS.Space.xs - Self.numberSize - DS.Space.xxs) / Self.lineHeight))

		return Button {
			nav.show(day)
		} label: {
			VStack(alignment: detailed ? .leading : .center, spacing: DS.Space.xxs) {
				dayNumber(day, today: today, muted: !inPeriod)
				if detailed && lines > 0 {
					entryList(events, lines: lines)
				} else {
					HStack(spacing: 3) {
						ForEach(events.prefix(3)) { mark($0) }
					}
					.frame(height: 8)
				}
			}
			.padding(DS.Space.xs)
			.frame(maxWidth: .infinity, alignment: detailed ? .leading : .center)
			.frame(height: max(0, height), alignment: .top)
			.clipped()
			.background(selected ? DS.tintSoft : Color.clear, in: shape)
			.contentShape(Rectangle())
		}
		.buttonStyle(HoverableRowStyle())
		.accessibilityLabel(Self.dayTitle(day) + (today ? ", heute" : ""))
		.accessibilityValue(!inPeriod ? "" : count == 1 ? "1 Eintrag" : "\(count) Einträge")
		.accessibilityAddTraits(selected ? .isSelected : [])
		.accessibilityIdentifier("calendar.day.\(Fmt.dayKeyFormatter.string(from: day))")
	}

	private func dayNumber(_ day: Date, today: Bool, muted: Bool) -> some View {
		Text("\(calendar.component(.day, from: day))")
			.font(.callout.monospacedDigit().weight(today ? .semibold : .regular))
			.foregroundStyle(today ? DS.onAccent : muted ? DS.textTertiary : DS.textPrimary)
			.lineLimit(1)
			.fixedSize()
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
#endif
