import HorizontKit
import SwiftUI

struct QuickAddTaskView: View {
	private let isTask: Bool
	private let onCreated: (Date?) -> Void

	@Environment(AppStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	@FocusState private var summaryFocused: Bool

	@State private var initialDueDay: Date?
	@State private var initialDraft: EventDraft
	@State private var summary: String
	@State private var calendarID: String?
	@State private var suggestedCalendarID: String?
	@State private var offeredInitialSelection = false
	@State private var category: String?
	@State private var hasDueDate: Bool
	@State private var dueDate: Date
	@State private var location = ""
	@State private var draft: EventDraft
	@State private var recurrence: EventRecurrence?
	@State private var error: String?
	@State private var saving = false

	/// Ohne `date` startet eine Aufgabe ohne Fälligkeit.
	/// `exactTime`: Die Uhrzeit in `date` ist bewusst gewählt.
	init(initialEvent: Bool = false, date initialDate: Date? = Date(), title: String = "", exactTime: Bool = false,
	     onCreated: @escaping (Date?) -> Void = { _ in }) {
		isTask = !initialEvent
		let date = initialDate ?? .now
		let calendar = Calendar.current
		let day = calendar.startOfDay(for: date)
		// Heute: nächste volle Stunde ab jetzt, spät abends also schon morgen. Der
		// übergebene Tag kann eine ältere Uhrzeit tragen. Andere Tage: 9:00.
		let start: Date
		if exactTime {
			start = date
		} else if calendar.isDateInToday(date) {
			start = calendar.dateInterval(of: .hour, for: .now)?.end ?? date
		} else {
			start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
		}
		let eventDraft = EventDraft(start: start, calendar: calendar)
		_summary = State(initialValue: title)
		_initialDraft = State(initialValue: eventDraft)
		_initialDueDay = State(initialValue: initialDate == nil ? nil : day)
		_draft = State(initialValue: eventDraft)
		_hasDueDate = State(initialValue: initialDate != nil)
		_dueDate = State(initialValue: day)
		self.onCreated = onCreated
	}

	var body: some View {
		ItemEditor(title: isTask ? "Neue Aufgabe" : "Neuer Termin",
		           saveTitle: isTask ? "Aufgabe anlegen" : "Termin anlegen",
		           saveIdentifier: "quickadd.save", saving: saving, canSave: canSave,
		           hasChanges: hasChanges, error: error, save: save) {
			ItemField(title: "Titel") {
				TextField("Titel", text: $summary, prompt: dsPrompt("Titel"))
					.dsField()
					.focused($summaryFocused)
					.accessibilityIdentifier("quickadd.summary")
			}
			calendarField
			if isTask {
				ItemCategoryField(categories: store.categories, category: $category)
				ItemDueField(hasDueDate: $hasDueDate, date: $dueDate)
			} else {
				ItemEventFields(location: $location, draft: $draft)
				ItemField(title: "Wiederholen") {
					Picker("Wiederholen", selection: $recurrence) {
						Text("Nie").tag(Optional<EventRecurrence>.none)
						ForEach(EventRecurrence.allCases) { rule in
							Text(rule.label).tag(Optional(rule))
						}
					}
					.accessibilityIdentifier("event.recurrence")
				}
			}
		}
		.onChange(of: eligibleCalendars, initial: true) { suggestCalendar() }
		.defaultFocus($summaryFocused, true)
	}

	private var eligibleCalendars: [CalendarView] {
		store.entryCalendars(forTasks: isTask)
	}

	private var selectedCalendar: CalendarView? {
		eligibleCalendars.first { $0.id == calendarID }
	}

	private func suggestCalendar() {
		guard !offeredInitialSelection, !eligibleCalendars.isEmpty else { return }
		offeredInitialSelection = true
		suggestedCalendarID = store.suggestedCalendar(forTasks: isTask)?.id
		calendarID = suggestedCalendarID
	}

	private var calendarField: some View {
		ItemField(title: "Kalender") {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				if !eligibleCalendars.isEmpty || calendarID != nil {
					Picker("Kalender", selection: $calendarID) {
						Text("Kalender auswählen").tag(Optional<String>.none)
						if let calendarID, selectedCalendar == nil {
							Text("Bisherige Auswahl nicht verfügbar")
								.tag(Optional(calendarID))
								.disabled(true)
						}
						ForEach(eligibleCalendars) { calendar in
							ItemCalendarLabel(name: calendar.name, color: calendar.color,
							                  connection: calendar.connectionName)
								.tag(Optional(calendar.id))
						}
					}
					.disabled(eligibleCalendars.isEmpty)
				}
				if calendarID != nil && selectedCalendar == nil {
					Text("Der gewählte Kalender ist für diesen Eintrag nicht mehr verfügbar.")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.danger)
				}
				if let error = store.calendarsError {
					ErrorBanner(message: error, retry: { Task { await store.loadCalendars() } })
				} else if eligibleCalendars.isEmpty {
					Text(store.calendarsLoaded
					     ? (isTask ? "Kein sichtbarer, beschreibbarer Aufgabenkalender verfügbar."
					               : "Kein sichtbarer, beschreibbarer Terminkalender verfügbar.")
					     : "Kalender werden geladen …")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
				}
			}
		}
	}

	private var dueDay: Date? { hasDueDate ? dueDate : nil }

	private var hasChanges: Bool {
		!summary.isEmpty || calendarID != suggestedCalendarID || category != nil || dueDay != initialDueDay
			|| !location.isEmpty || draft != initialDraft || recurrence != nil
	}

	private var canSave: Bool {
		!summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
			&& selectedCalendar != nil && (isTask || draft.validationError == nil)
	}

	private func save() {
		guard !saving, canSave, let calendar = selectedCalendar else { return }
		let title = summary.trimmingCharacters(in: .whitespacesAndNewlines)
		let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
		let day = isTask ? dueDay : draft.start
		saving = true
		error = nil
		Task {
			let failure: String?
			if isTask {
				failure = await store.createTask(
					summary: title, calendarId: calendar.id, category: category,
					dueKey: day.map { Fmt.dayKeyFormatter.string(from: $0) })
			} else {
				failure = await store.createEvent(
					summary: title, calendarId: calendar.id, dayKey: draft.dayKey,
					allDay: draft.allDay, startMs: draft.startMs, endMs: draft.endMs,
					endDateKey: draft.endDateKey, recurrence: recurrence, location: place.isEmpty ? nil : place)
			}
			saving = false
			if let failure {
				error = failure
			} else {
				dismiss()
				onCreated(day)
			}
		}
	}
}
