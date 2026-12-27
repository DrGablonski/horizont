#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

public struct NewEntryDialog: View {
	private let isTask: Bool
	private let onCreated: (Date?) -> Void

	private let store: any EntryStore
	private let calendarsLoaded: Bool
	private let calendarsError: String?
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
	public init(store: any EntryStore, calendarsLoaded: Bool, calendarsError: String?,
	            initialEvent: Bool = false, date initialDate: Date? = Date(), title: String = "", exactTime: Bool = false,
	     onCreated: @escaping (Date?) -> Void = { _ in }) {
		self.store = store
		self.calendarsLoaded = calendarsLoaded
		self.calendarsError = calendarsError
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

	public var body: some View {
		DialogEditor(title: isTask ? "Neue Aufgabe" : "Neuer Termin",
		           saveTitle: isTask ? "Aufgabe anlegen" : "Termin anlegen",
		           saveIdentifier: "quickadd.save", saving: saving, canSave: canSave,
		           hasChanges: hasChanges, error: error, save: save) {
			DialogField("Titel") {
				TextField("Titel", text: $summary, prompt: dsPrompt("Titel"))
					.accessibilityLabel("Titel")
					.dsField()
					.focused($summaryFocused)
					.accessibilityIdentifier("quickadd.summary")
					.submitLabel(.done)
					.onSubmit(save)
			}
			calendarField
			if isTask {
				ItemCategoryField(categories: store.categories, category: $category)
				ItemDueField(hasDueDate: $hasDueDate, date: $dueDate)
			} else {
				DialogField("Ort") {
					TextField("Ort", text: $location, prompt: dsPrompt("Optional"))
						.accessibilityLabel("Ort")
						.dsField()
				}
				ItemTimeFields(draft: $draft)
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
		.defaultFocus($summaryFocused, summary.isEmpty)
		.task {
			if !calendarsLoaded && calendarsError == nil { await store.loadCalendars() }
		}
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
		DialogField("Kalender") {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				if !eligibleCalendars.isEmpty || calendarID != nil {
					calendarMenu
				}
				if calendarID != nil && selectedCalendar == nil {
					Text("Der gewählte Kalender ist für diesen Eintrag nicht mehr verfügbar.")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.danger)
				}
				if let error = calendarsError {
					ErrorBanner(message: error, retry: { Task { await store.loadCalendars() } })
				} else if eligibleCalendars.isEmpty {
					Text(calendarsLoaded
					     ? (isTask ? "Kein sichtbarer, beschreibbarer Aufgabenkalender verfügbar."
					               : "Kein sichtbarer, beschreibbarer Terminkalender verfügbar.")
					     : "Kalender werden geladen …")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
				}
			}
		}
	}

	/// Eigene Beschriftung: Die des Pickers wird bei großer Schrift abgeschnitten.
	private var calendarMenu: some View {
		let name = selectedCalendar.map { calendar in
			calendar.connectionName.map { "\(calendar.name) · \($0)" } ?? calendar.name
		} ?? "Kalender auswählen"
		return Menu {
			Picker("Kalender", selection: $calendarID) {
				ForEach(eligibleCalendars) { calendar in
					ItemCalendarLabel(name: calendar.name, color: calendar.color,
					                  connection: calendar.connectionName)
						.tag(Optional(calendar.id))
				}
			}
		} label: {
			HStack(spacing: DS.Space.xs) {
				Text(name)
					.multilineTextAlignment(.leading)
					.fixedSize(horizontal: false, vertical: true)
				Image(systemName: "chevron.up.chevron.down")
					.font(.caption)
					.accessibilityHidden(true)
			}
			.foregroundStyle(DS.accent)
			.frame(minHeight: DS.touchTarget)
			.contentShape(Rectangle())
		}
		.disabled(eligibleCalendars.isEmpty)
		.accessibilityLabel("Kalender")
		.accessibilityValue(name)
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
#endif
