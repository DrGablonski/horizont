import HorizontKit
import SwiftUI

struct EditItemView: View {
	private let event: EventItem
	private let initialDraft: EventDraft
	private let originalDueDate: Date?

	@Environment(AppStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	@FocusState private var summaryFocused: Bool

	@State private var summary: String
	@State private var category: String?
	@State private var hasDueDate: Bool
	@State private var dueDate: Date
	@State private var location: String
	@State private var draft: EventDraft
	@State private var error: String?
	@State private var saving = false

	init(event: EventItem) {
		let due = event.taskDueDate
		let eventDraft = EventDraft(startMs: event.startMs, endMs: event.endMs, allDay: event.allDay)
		self.event = event
		initialDraft = eventDraft
		originalDueDate = due
		_summary = State(initialValue: event.summary)
		_category = State(initialValue: event.category)
		_hasDueDate = State(initialValue: due != nil)
		_dueDate = State(initialValue: due ?? Calendar.current.startOfDay(for: .now))
		_location = State(initialValue: event.location ?? "")
		_draft = State(initialValue: eventDraft)
	}

	private var isTask: Bool { event.kind == "task" }
	private var calendar: CalendarView? { store.calendars.first { $0.id == event.calendarId } }
	private var writeRestriction: String? { event.itemWriteRestriction(in: store.calendars) }

	var body: some View {
		ItemEditor(title: isTask ? "Aufgabe bearbeiten" : "Termin bearbeiten",
		           saveTitle: isTask ? "Aufgabe speichern" : "Termin speichern",
		           saveIdentifier: "itemedit.save", saving: saving, canSave: canSave,
		           hasChanges: hasChanges, error: error ?? writeRestriction, save: save) {
			ItemField(title: "Titel") {
				TextField("Titel", text: $summary)
					.focused($summaryFocused)
			}
			ItemField(title: "Kalender") {
				ItemCalendarLabel(name: event.calendarName, color: event.calendarColor,
				                  connection: calendar?.connectionName)
			}
			if isTask {
				ItemCategoryField(categories: store.categories, category: $category)
				dueField
			} else {
				ItemEventFields(location: $location, draft: $draft)
				if event.recurring == true {
					Label("Die Änderung gilt nur für dieses Vorkommen.", systemImage: "repeat")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
						.padding(.leading, ItemFieldStyle.contentInset)
				}
			}
		}
		.defaultFocus($summaryFocused, true)
	}

	private var dueField: some View {
		ItemField(title: "Fälligkeit") {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				Toggle("Fälligkeit", isOn: $hasDueDate)
					.toggleStyle(.switch)
					.controlSize(.small)
				if hasDueDate {
					if let originalDueDate, event.dueMs != nil {
						Text(originalDueDate.formatted(date: .abbreviated, time: .shortened))
							.accessibilityLabel("Fällig am \(originalDueDate.formatted(date: .long, time: .shortened))")
					} else {
						ItemDueDateField(date: $dueDate)
					}
				} else {
					Text("Ohne Fälligkeit").foregroundStyle(DS.textSecondary)
				}
			}
		}
	}

	private var hasChanges: Bool {
		if summary != event.summary { return true }
		if isTask {
			return category != event.category || hasDueDate != (originalDueDate != nil)
				|| (hasDueDate && dueDate != originalDueDate)
		}
		return location != (event.location ?? "") || draft != initialDraft
	}

	private var canSave: Bool {
		writeRestriction == nil && !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
			&& (isTask || draft.validationError == nil)
	}

	private func save() {
		guard !saving, canSave else { return }
		let title = summary.trimmingCharacters(in: .whitespacesAndNewlines)
		let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
		saving = true
		error = nil
		Task {
			let failure: String?
			if isTask {
				// Das Update-API nimmt hier Datum oder Löschmarker an. Die bestehende
				// Uhrzeit bleibt erhalten, indem das Fristfeld beim Patch ausgelassen wird.
				let dueKey = hasDueDate && event.dueMs == nil
					? Fmt.dayKeyFormatter.string(from: dueDate) : event.dueKey
				failure = await store.updateTaskEdit(
					event, summary: title, category: category, dueKey: dueKey,
					clearDue: !hasDueDate && originalDueDate != nil,
					clearCategory: category == nil && event.category != nil)
			} else {
				failure = await store.updateEventEdit(
					event, summary: title, allDay: draft.allDay, dayKey: draft.dayKey,
					startMs: draft.startMs, location: place.isEmpty ? nil : place,
					endMs: draft.endMs, endDateKey: draft.endDateKey)
			}
			saving = false
			if let failure { error = failure } else { dismiss() }
		}
	}
}
