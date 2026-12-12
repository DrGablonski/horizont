#if canImport(SwiftUI)
import SwiftUI

public struct HorizontCalendarView: View {
	@Environment(\.dismiss) private var dismiss
	@State private var date = Date()
	@State private var weekly = false
	@State private var query = ""
	@State private var month: ArchiveMonth?
	@State private var results: CalendarResults?
	@State private var failure: String?
	@State private var revision = 0

	private let client: APIClient
	private let calendar = Calendar(identifier: .gregorian)

	public init(client: APIClient) {
		self.client = client
	}

	private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
	private var key: String {
		String(format: "%04d-%02d-%02d", calendar.component(.year, from: date),
			   calendar.component(.month, from: date), calendar.component(.day, from: date))
	}

	private struct Request: Equatable {
		let month: String
		let term: String
		let revision: Int
	}

	public var body: some View {
		let request = Request(month: String(key.prefix(7)), term: term, revision: revision)
		NavigationStack {
			List {
				if term.isEmpty {
					Section { controls }
				} else {
					Text("Termine von einem Jahr zurück bis ein Jahr voraus · Alle Aufgaben und Workflows")
						.font(.footnote).foregroundStyle(.secondary)
				}
				if let failure {
					warning(failure)
				} else if term.isEmpty, let month, month.monthKey == request.month {
					if let error = month.error { warning(error) }
					if !month.configured {
						Text("Kein Kalender eingerichtet.")
					} else {
						agenda(month.days)
					}
				} else if !term.isEmpty, let results {
					searchResults(results)
				} else {
					ProgressView(term.isEmpty ? "Kalender wird geladen …" : "Suche läuft …")
						.frame(maxWidth: .infinity)
				}
			}
			.navigationTitle("Kalender")
			#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
			.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
						prompt: "Termine, Aufgaben, Workflows")
			#else
			.searchable(text: $query, prompt: "Termine, Aufgaben, Workflows")
			#endif
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Fertig") { dismiss() }
				}
			}
			.task(id: request) { await load(request) }
		}
		.environment(\.calendar, calendar)
		.environment(\.locale, Locale(identifier: "de_DE"))
		#if os(macOS)
		.frame(minWidth: 580, idealWidth: 680, minHeight: 590, idealHeight: 740)
		#endif
	}

	@MainActor private func load(_ request: Request) async {
		failure = nil
		results = nil
		month = nil
		do {
			if request.term.isEmpty {
				let value = try await client.calendarMonth(request.month)
				try Task.checkCancellation()
				guard value.monthKey == request.month else { throw APIError.decoding }
				month = value
			} else {
				try await Task.sleep(for: .milliseconds(300))
				let value = try await client.calendarSearch(request.term)
				try Task.checkCancellation()
				results = value
			}
		} catch {
			if !Task.isCancelled { failure = error.localizedDescription }
		}
	}

	private func warning(_ message: String) -> some View {
		VStack(alignment: .leading, spacing: 8) {
			Label(message, systemImage: "exclamationmark.triangle")
			Button("Erneut versuchen") { revision += 1 }
		}
	}

	private var controls: some View {
		VStack(spacing: 12) {
			Picker("Ansicht", selection: $weekly) {
				Text("Monat").tag(false)
				Text("Woche").tag(true)
			}.pickerStyle(.segmented).labelsHidden()
			HStack {
				arrow(-1)
				Spacer()
				DatePicker("Datum wählen", selection: $date, displayedComponents: .date)
					.labelsHidden().datePickerStyle(.compact)
				Spacer()
				arrow(1)
			}
			HStack {
				Text(date, format: .dateTime.month(.wide).year()).font(.headline)
				Spacer()
				Button("Heute") { date = Date() }
			}
		}.buttonStyle(.borderless).padding(.vertical, 4)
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
				.frame(width: 44, height: 44).contentShape(Rectangle())
		}.accessibilityLabel(title).help(title)
	}

	@ViewBuilder private func agenda(_ days: [DayGroup]) -> some View {
		if let index = days.firstIndex(where: { $0.dayKey == key }) {
			let start = index - index % 7
			let visible = weekly ? Array(days.dropFirst(start).prefix(7)) : days
			Section {
				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
					ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { name in
						Text(name).font(.caption.bold()).foregroundStyle(.secondary)
					}
					ForEach(visible) { day in
						cell(day, offset: (days.firstIndex(where: { $0.dayKey == day.dayKey }) ?? index) - index)
					}
				}.padding(.vertical, 6)
			}
			ForEach(weekly ? visible : [days[index]]) { day in
				Section {
					if day.events.isEmpty {
						Text("Keine Einträge").foregroundStyle(.secondary)
					}
					ForEach(day.events) { event in CalendarEntry(event: event) }
				} header: {
					Text(day.label).foregroundStyle(day.dayKey == key ? Color.accentColor : Color.secondary)
				}
			}
		} else {
			warning("Für dieses Datum fehlen Kalenderdaten.")
		}
	}

	private func cell(_ day: DayGroup, offset: Int) -> some View {
		let selected = day.dayKey == key
		let adjacent = day.dayKey.prefix(7) != key.prefix(7)
		return Button {
			if let next = calendar.date(byAdding: .day, value: offset, to: date) { date = next }
		} label: {
			VStack(spacing: 3) {
				Text(String(Int(day.dayKey.suffix(2)) ?? 0))
					.font(.body.monospacedDigit()).fontWeight(day.isToday ? .bold : .regular)
				HStack(spacing: 2) {
					ForEach(0..<min(day.events.count, 3), id: \.self) { _ in
						Circle().frame(width: 4, height: 4)
					}
				}.frame(height: 4)
			}
			.frame(maxWidth: .infinity, minHeight: 44)
			.foregroundStyle(selected ? Color.white : (adjacent ? Color.secondary : Color.primary))
			.background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
			.overlay {
				if day.isToday { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2) }
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel(day.label + (day.isToday ? ", heute" : ""))
		.accessibilityValue("\(day.events.count) Einträge")
		.accessibilityAddTraits(selected ? .isSelected : [])
	}

	@ViewBuilder private func searchResults(_ hits: CalendarResults) -> some View {
		if let error = hits.error { warning(error) }
		if hits.events.isEmpty && hits.workflows.isEmpty && hits.error == nil {
			ContentUnavailableView.search(text: term)
		}
		if !hits.events.isEmpty {
			Section("Termine und Aufgaben (\(hits.events.count))") {
				ForEach(hits.events) { event in CalendarEntry(event: event) }
			}
		}
		if !hits.workflows.isEmpty {
			Section("Workflows (\(hits.workflows.count))") {
				ForEach(hits.workflows) { workflow in
					NavigationLink {
						List {
							if !workflow.notes.isEmpty { Text(workflow.notes) }
							Section("Schritte") {
								ForEach(workflow.steps) { step in
									Label(step.title, systemImage: step.done ? "checkmark.circle.fill" : "circle")
								}
							}
						}.navigationTitle(workflow.title)
					} label: {
						VStack(alignment: .leading) {
							Text(workflow.title).font(.headline)
							Text("\(workflow.steps.filter(\.done).count) von \(workflow.steps.count) erledigt")
								.font(.subheadline).foregroundStyle(.secondary)
						}
					}
				}
			}
		}
	}
}

private struct CalendarEntry: View {
	let event: EventItem
	private var task: Bool { event.kind == "task" }
	private var symbol: String {
		task ? (event.completed == true ? "checkmark.circle.fill" : "circle") : "calendar"
	}
	private var timing: String {
		if task {
			let due = event.dueKey.map { "Fällig am " + $0 } ?? "Ohne Fälligkeit"
			return (event.completed == true ? "Erledigt" : (event.overdue == true ? "Überfällig" : "Offen")) + " · " + due
		}
		let start = Date(timeIntervalSince1970: Double(event.startMs) / 1000)
		let end = Date(timeIntervalSince1970: Double(event.endMs) / 1000)
		let format = Date.FormatStyle(date: .abbreviated, time: event.allDay ? .omitted : .shortened)
			.locale(Locale(identifier: "de_DE"))
		if event.allDay {
			let last = end.addingTimeInterval(-1)
			let range = last > start && !Calendar.current.isDate(start, inSameDayAs: last)
				? " – " + last.formatted(format) : ""
			return start.formatted(format) + range + " · Ganztägig"
		}
		return start.formatted(format) + " – " + end.formatted(format)
	}

	var body: some View {
		NavigationLink {
			List {
				Section(task ? "Aufgabe" : "Termin") {
					Text(event.summary).font(.title2.bold())
					Label(timing, systemImage: symbol)
					LabeledContent("Kalender", value: event.calendarName)
					if let category = event.category { LabeledContent("Kategorie", value: category) }
					if let location = event.location, !location.isEmpty {
						Label(location, systemImage: "mappin.and.ellipse")
					}
				}
				if let notes = event.description, !notes.isEmpty {
					Section("Beschreibung") { Text(notes) }
				}
			}.textSelection(.enabled).navigationTitle("Details")
		} label: {
			Label {
				VStack(alignment: .leading, spacing: 3) {
					Text(event.summary).font(.headline).strikethrough(event.completed == true)
					Text(timing).font(.subheadline)
					Text(event.calendarName).font(.caption).foregroundStyle(.secondary)
				}
			} icon: {
				Image(systemName: symbol).foregroundStyle(Color.accentColor)
			}
		}
	}
}
#endif
