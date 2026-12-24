import HorizontKit
import SwiftUI

struct CalendarGrid: View {
	@Binding var date: Date
	@Binding var weekly: Bool
	let entries: [String: [EventItem]]
	/// Raster füllt die verfügbare Höhe und zeigt Einträge in den Zellen.
	var fillsHeight: Bool = false
	let onSelect: () -> Void

	private static let locale = Locale(identifier: "de_DE")
	private static let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.firstWeekday = 2
		calendar.minimumDaysInFirstWeek = 4
		return calendar
	}()

	private static let lineHeight: CGFloat = 15

	private var calendar: Calendar { Self.calendar }

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			header
			if fillsHeight {
				filledGrid
			} else {
				compactGrid
			}
		}
		.padding(DS.Space.lg)
		.frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
		.dsCard()
		.environment(\.calendar, calendar)
		.environment(\.locale, Self.locale)
	}

	/// Kopf in einer Zeile; bei wenig Platz rutscht der Zeitraum-Umschalter darunter.
	private var header: some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: DS.Space.sm) {
				title.lineLimit(1)
				Spacer(minLength: DS.Space.sm)
				periodPicker
				navigation
			}
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				HStack(spacing: DS.Space.sm) {
					title
					Spacer(minLength: DS.Space.sm)
					navigation
				}
				periodPicker
			}
		}
	}

	private var title: some View {
		Text(periodTitle)
			.font(DS.Typo.cardTitle)
			.foregroundStyle(DS.textPrimary)
	}

	private var periodPicker: some View {
		Picker("Zeitraum", selection: $weekly) {
			Text("Woche").tag(true)
			Text("Monat").tag(false)
		}
		.pickerStyle(.segmented)
		.labelsHidden()
		.fixedSize()
	}

	private var navigation: some View {
		HStack(spacing: DS.Space.xs) {
			arrow(-1)
			Button("Heute") { date = .now }
				.ghostButton()
			arrow(1)
			DateJumpButton(date: $date, calendar: calendar)
		}
		.fixedSize()
	}

	private var weekdayColumns: [GridItem] {
		Array(repeating: GridItem(.flexible(), spacing: DS.Space.xs), count: 7)
	}

	private var compactGrid: some View {
		LazyVGrid(columns: weekdayColumns, spacing: DS.Space.xs) {
			ForEach(Fmt.weekdayHeaders, id: \.self) { weekday in
				weekdayLabel(weekday)
			}
			ForEach(gridDates, id: \.self) { day in
				dayCell(day, size: nil)
			}
		}
	}

	private var filledGrid: some View {
		let days = gridDates
		let weeks: [[Date]] = stride(from: 0, to: days.count, by: 7).map { start in
			Array(days[start..<min(start + 7, days.count)])
		}
		let rows = CGFloat(max(weeks.count, 1))
		let spacing = DS.Space.xs

		return VStack(spacing: spacing) {
			HStack(spacing: spacing) {
				ForEach(Fmt.weekdayHeaders, id: \.self) { weekday in
					weekdayLabel(weekday).frame(maxWidth: .infinity)
				}
			}
			GeometryReader { geometry in
				// Alle Zeilen und Spalten bekommen exakt denselben Anteil.
				let size = CGSize(
					width: max(0, (geometry.size.width - 6 * spacing) / 7),
					height: max(44, (geometry.size.height - (rows - 1) * spacing) / rows)
				)
				VStack(spacing: spacing) {
					ForEach(weeks, id: \.self) { week in
						HStack(spacing: spacing) {
							ForEach(week, id: \.self) { day in
								dayCell(day, size: size)
							}
						}
					}
				}
			}
			.frame(minHeight: rows * 44 + (rows - 1) * spacing)
		}
	}

	private func weekdayLabel(_ weekday: String) -> some View {
		Text(weekday)
			.font(DS.Typo.metaStrong)
			.foregroundStyle(DS.textSecondary)
	}

	private var gridDates: [Date] {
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
		return days
	}

	private var periodTitle: String {
		if weekly,
		   let week = calendar.dateInterval(of: .weekOfYear, for: date),
		   let sunday = calendar.date(byAdding: .day, value: 6, to: week.start) {
			let formatter = DateIntervalFormatter()
			formatter.calendar = calendar
			formatter.locale = Self.locale
			formatter.dateStyle = .medium
			return formatter.string(from: week.start, to: sunday)
		}
		return date.formatted(.dateTime.month(.wide).year().locale(Self.locale))
	}

	static func dayTitle(_ date: Date) -> String {
		date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(locale))
	}

	private func arrow(_ delta: Int) -> some View {
		let title = weekly ? (delta < 0 ? "Vorherige Woche" : "Nächste Woche")
			: (delta < 0 ? "Vorheriger Monat" : "Nächster Monat")
		return Button {
			if let next = calendar.date(byAdding: weekly ? .weekOfYear : .month, value: delta, to: date) {
				date = next
			}
		} label: {
			Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
		}
		.ghostButton()
		.accessibilityLabel(title)
		.help(title)
	}

	/// `size` ist nur im höhenfüllenden Raster gesetzt.
	private func dayCell(_ day: Date, size: CGSize?) -> some View {
		let inPeriod = weekly || calendar.isDate(day, equalTo: date, toGranularity: .month)
		// Tage außerhalb des Monats zeigen nur die Zahl.
		let events = inPeriod ? entries[Fmt.dayKeyFormatter.string(from: day)] ?? [] : []
		let count = events.count
		let today = calendar.isDateInToday(day)
		let selected = calendar.isDate(day, inSameDayAs: date)
		let shape = RoundedRectangle(cornerRadius: DS.Radius.md)

		// Innenabstand oben und unten, Tageszahl (20 pt) und Abstand darunter.
		let lines = size.map { max(0, Int(($0.height - 2 * DS.Space.xs - 20 - DS.Space.xxs) / Self.lineHeight)) } ?? 0
		let wideEnough = (size?.width ?? 0) >= 70
		let detailed = wideEnough && (count == 0 || lines > 0)

		return Button {
			date = day
			onSelect()
		} label: {
			Group {
				if detailed {
					VStack(alignment: .leading, spacing: DS.Space.xxs) {
						dayNumber(day, today: today, muted: !inPeriod)
						entryList(events, lines: lines)
					}
					.padding(DS.Space.xs)
				} else {
					VStack(spacing: DS.Space.xs) {
						dayNumber(day, today: today, muted: !inPeriod)
						Circle()
							.fill(count > 0 ? DS.accent : Color.clear)
							.frame(width: 5, height: 5)
					}
				}
			}
			.frame(maxWidth: .infinity, minHeight: 44, maxHeight: size == nil ? nil : .infinity,
			       alignment: detailed ? .topLeading : .center)
			.frame(width: size?.width, height: size?.height)
			.clipped()
			.background(selected ? DS.tintSoft : Color.clear, in: shape)
			.overlay {
				shape.strokeBorder(selected ? DS.accent : DS.border, lineWidth: selected ? 1.5 : 1)
			}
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
			.frame(width: 20, height: 20)
			.background(today ? DS.accent : Color.clear, in: Circle())
	}

	private func entryList(_ events: [EventItem], lines: Int) -> some View {
		// Passt nicht alles, belegt „+N weitere“ die letzte Zeile.
		let shown = events.count <= lines ? events.count : max(0, lines - 1)
		return VStack(alignment: .leading, spacing: 0) {
			ForEach(events.prefix(shown)) { event in
				let done = event.kind == "task" && event.completed == true
				HStack(spacing: DS.Space.xs) {
					Circle()
						.fill(Color(hex: event.calendarColor))
						.frame(width: 5, height: 5)
					Text(event.summary)
						.strikethrough(done)
						.font(.caption2)
						.foregroundStyle(done ? DS.textSecondary : DS.textPrimary)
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
}

/// Sprung zu einem beliebigen Datum über ein Popover.
private struct DateJumpButton: View {
	@Binding var date: Date
	let calendar: Calendar
	@State fileprivate var presented = false

	var body: some View {
		Button {
			presented = true
		} label: {
			Image(systemName: "calendar.badge.clock")
		}
		.ghostButton()
		.accessibilityLabel("Datum wählen")
		.help("Datum wählen")
		.popover(isPresented: $presented) {
			DatePicker("Datum wählen", selection: selection, displayedComponents: .date)
				.datePickerStyle(.graphical)
				.labelsHidden()
				.padding(DS.Space.md)
				.environment(\.calendar, calendar)
		}
	}

	private var selection: Binding<Date> {
		Binding {
			date
		} set: { newDate in
			date = newDate
			presented = false
		}
	}
}
