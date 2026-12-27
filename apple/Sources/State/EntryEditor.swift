import HorizontKit
import Observation
import SwiftUI

/// Entwurf eines Eintrags, der in der Liste aufgeklappt ist.
@MainActor
@Observable
final class EntryEditor {
	let event: EventItem
	/// Stelle in der Liste: Mehrtägige Termine stehen mit derselben id an mehreren Tagen.
	let slot: String
	/// Ansicht, in der die Kachel aufgeklappt wurde.
	let place: MacNavigation.Place
	let originalDueDate: Date?

	var summary: String
	var category: String?
	var hasDueDate: Bool
	var dueDate: Date
	var location: String
	var draft: EventDraft
	private(set) var saving = false
	private(set) var error: String?

	/// Steht die Kachel gerade in einer Liste? Der Eintrag kann inzwischen fehlen.
	@ObservationIgnored var shown = false
	@ObservationIgnored private let initialDraft: EventDraft
	@ObservationIgnored private var pending: Task<Bool, Never>?

	init(event: EventItem, slot: String, place: MacNavigation.Place) {
		let due = event.taskDueDate
		let eventDraft = EventDraft(startMs: event.startMs, endMs: event.endMs, allDay: event.allDay)
		self.event = event
		self.slot = slot
		self.place = place
		originalDueDate = due
		initialDraft = eventDraft
		summary = event.summary
		category = event.category
		hasDueDate = due != nil
		dueDate = due ?? Calendar.current.startOfDay(for: .now)
		location = event.location ?? ""
		draft = eventDraft
	}

	var isTask: Bool { event.kind == "task" }

	var hasChanges: Bool {
		if summary != event.summary { return true }
		if isTask {
			return category != event.category || hasDueDate != (originalDueDate != nil)
				|| (hasDueDate && dueDate != originalDueDate)
		}
		return location != (event.location ?? "") || draft != initialDraft
	}

	/// `true`: Es gibt nichts (mehr) zu speichern. Ein laufendes Speichern wird
	/// abgewartet statt doppelt gesendet.
	func save(_ store: AppStore) async -> Bool {
		if let pending { return await pending.value }
		guard hasChanges, event.itemWriteRestriction(in: store.calendars) == nil else {
			error = nil
			return true
		}
		let title = summary.components(separatedBy: .newlines).joined(separator: " ")
			.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !title.isEmpty else {
			error = "Der Titel darf nicht leer sein."
			return false
		}
		if !isTask, let message = draft.validationError {
			error = message
			return false
		}
		saving = true
		error = nil
		let task = Task { await send(title, store) }
		pending = task
		return await task.value
	}

	private func send(_ title: String, _ store: AppStore) async -> Bool {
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
			let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
			failure = await store.updateEventEdit(
				event, summary: title, allDay: draft.allDay, dayKey: draft.dayKey,
				startMs: draft.startMs, location: place.isEmpty ? nil : place,
				endMs: draft.endMs, endDateKey: draft.endDateKey)
		}
		saving = false
		error = failure
		pending = nil
		return failure == nil
	}
}
