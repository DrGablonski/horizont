import HorizontKit
import SwiftUI

/// Eingabezeile von Startseite und Kalender. Ohne Uhrzeit entsteht eine Aufgabe, mit Uhrzeit
/// ein Termin. Alles Weitere (Ort, Serie, anderer Kalender) steht im Editor.
struct EntryComposer: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@FocusState private var focused: Bool

	@State private var text = ""
	/// Ohne eigene Auswahl gilt der gewählte Kalendertag, sonst heute, auch wenn
	/// das Fenster über Mitternacht offen bleibt.
	@State private var pickedDay: Date?
	@State private var undated = false
	@State private var time: Date?
	@State private var picksDay = false
	@State private var picksTime = false
	@State private var saving = false

	private var title: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
	private var isTask: Bool { time == nil }
	private var standardDay: Date { Calendar.current.startOfDay(for: nav.targetDay) }
	private var day: Date? { undated ? nil : pickedDay ?? standardDay }

	var body: some View {
		HStack(spacing: DS.Space.md) {
			Image(systemName: "plus")
				.foregroundStyle(DS.accent)
				.accessibilityHidden(true)
			TextField("Aufgabe oder Termin", text: $text, prompt: dsPrompt("Aufgabe oder Termin"))
				.textFieldStyle(.plain)
				.focused($focused)
				.onSubmit(create)
				.onExitCommand { reset() }
				.disabled(saving)
				.accessibilityIdentifier("home.composer")
			if !title.isEmpty {
				Button("Mehr …", action: openEditor)
					.foregroundStyle(DS.textSecondary)
					.help("Im Editor öffnen")
				Button(isTask ? "Aufgabe anlegen" : "Termin anlegen", action: create)
					.fontWeight(.semibold)
					.foregroundStyle(DS.accent)
			}
			dayButton
			timeButton
		}
		.buttonStyle(.plain)
		.composerField(focused: focused)
		.onTapGesture { focused = true }
		// Ein Klick auf einen anderen Kalendertag gilt auch hier.
		.onChange(of: nav.date) { pick(nil) }
	}

	private var dayButton: some View {
		Button {
			picksDay = true
		} label: {
			pickerLabel("calendar", value: day.map(Self.dayLabel) ?? "Ohne Datum", active: day != nil)
		}
		.help("Datum")
		.accessibilityLabel("Datum: \(day.map(Self.dayLabel) ?? "Ohne Datum")")
		.popover(isPresented: $picksDay, arrowEdge: .top) {
			VStack(spacing: DS.Space.sm) {
				DatePicker("Datum", selection: Binding(get: { day ?? .now }, set: { pick($0) }), displayedComponents: .date)
					.datePickerStyle(.graphical)
					.labelsHidden()
				Button(undated ? Self.dayLabel(standardDay) : "Ohne Datum") {
					if undated {
						pick(nil)
					} else {
						// Eine Uhrzeit setzt immer einen Tag voraus.
						undated = true
						time = nil
					}
					picksDay = false
				}
			}
			.padding(DS.Space.md)
		}
	}

	private var timeButton: some View {
		Button {
			if time == nil { suggestTime() }
			picksTime = true
		} label: {
			pickerLabel("clock", value: time.map { $0.formatted(date: .omitted, time: .shortened) }, active: time != nil)
		}
		.help("Uhrzeit. Damit wird der Eintrag ein Termin.")
		.accessibilityLabel(time.map { "Uhrzeit: \($0.formatted(date: .omitted, time: .shortened))" } ?? "Uhrzeit setzen")
		.popover(isPresented: $picksTime, arrowEdge: .top) {
			HStack(spacing: DS.Space.md) {
				DatePicker("Uhrzeit", selection: Binding(get: { time ?? .now }, set: { time = $0 }), displayedComponents: .hourAndMinute)
					.datePickerStyle(.stepperField)
					.labelsHidden()
				Button("Ohne Uhrzeit") {
					time = nil
					picksTime = false
				}
			}
			.padding(DS.Space.md)
		}
	}

	/// `nil` steht für den vorgegebenen Tag.
	private func pick(_ day: Date?) {
		pickedDay = day
		undated = false
	}

	/// Nächste volle Stunde. Nach 23 Uhr liegt sie am Folgetag, dann wandert „Heute“ mit.
	private func suggestTime() {
		let calendar = Calendar.current
		guard let next = calendar.dateInterval(of: .hour, for: .now)?.end else { return }
		time = next
		if undated { pick(nil) }
		if let day, calendar.isDateInToday(day), !calendar.isDateInToday(next) {
			pick(calendar.startOfDay(for: next))
		}
	}

	private func pickerLabel(_ icon: String, value: String?, active: Bool) -> some View {
		HStack(spacing: DS.Space.xs) {
			Image(systemName: icon)
			if let value { Text(value).font(.callout.monospacedDigit()) }
		}
		.foregroundStyle(active ? DS.accent : DS.textSecondary)
		.frame(minWidth: 20, minHeight: 28)
		.contentShape(Rectangle())
	}

	private static func dayLabel(_ day: Date) -> String {
		if Calendar.current.isDateInToday(day) { return "Heute" }
		if Calendar.current.isDateInTomorrow(day) { return "Morgen" }
		return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "de_DE")))
	}

	/// Beginn eines Termins: gewählter Tag samt Uhrzeit.
	private var moment: Date {
		let base = day ?? .now
		guard let time else { return base }
		let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
		return Calendar.current.date(
			bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: base) ?? base
	}

	private func openEditor() {
		nav.sheet = .create(event: !isTask, date: isTask ? day : moment, title: title, exactTime: !isTask)
		reset()
	}

	private func create() {
		guard !saving, !title.isEmpty else { return }
		// Ohne eindeutigen Kalender entscheidet der Nutzer im Editor.
		guard let calendar = store.suggestedCalendar(forTasks: isTask) else { return openEditor() }
		let summary = title, moment = moment, isTask = isTask, dueDay = day
		saving = true
		Task {
			let failure: String?
			if isTask {
				failure = await store.createTask(
					summary: summary, calendarId: calendar.id, category: nil,
					dueKey: dueDay.map { Fmt.dayKeyFormatter.string(from: $0) })
			} else {
				let draft = EventDraft(start: moment, calendar: .current)
				failure = await store.createEvent(
					summary: summary, calendarId: calendar.id, dayKey: draft.dayKey, allDay: false,
					startMs: draft.startMs, endMs: draft.endMs)
			}
			saving = false
			if let failure {
				store.actionError = failure
			} else {
				reset()
				let savedDay = isTask ? dueDay : moment
				if !isVisible(savedDay) { nav.saved = .init(day: savedDay) }
			}
			focused = true
		}
	}

	/// Steht der neue Eintrag schon auf der gezeigten Seite?
	private func isVisible(_ day: Date?) -> Bool {
		if nav.section == .calendar { return day.map(nav.calendarShows) ?? false }
		// Aufgaben ohne Datum stehen unter „Jetzt“ bei heute.
		let today = Calendar.current.startOfDay(for: .now)
		let target = Calendar.current.startOfDay(for: day ?? today)
		guard nav.period == .now, let end = Calendar.current.date(byAdding: .day, value: 2, to: today) else { return false }
		return (today...end).contains(target)
	}

	private func reset() {
		text = ""
		pick(nil)
		time = nil
	}
}
