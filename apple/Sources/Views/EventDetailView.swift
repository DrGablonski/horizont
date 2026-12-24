import HorizontKit
import SwiftUI

struct EventDetailView: View {
	let event: EventItem
	var onToggle: () async -> Void = {}
	var onEdit: (EventItem) -> Void = { _ in }
	var onRequestDelete: (EventItem) -> Void = { _ in }

	@Environment(AppStore.self) private var store
	@Environment(\.dismiss) private var dismiss
	@State private var toggling = false
	@State private var toggleError: String?

	private var isTask: Bool { event.kind == "task" }
	private var isDone: Bool { isTask && event.itemCompleted }
	private var calendar: CalendarView? { store.calendars.first { $0.id == event.calendarId } }
	private var writeRestriction: String? { event.itemWriteRestriction(in: store.calendars) }

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: DS.Space.lg) {
					header
					metadata
					if let description = event.description, !description.isEmpty {
						Text(description)
							.font(.callout)
							.textSelection(.enabled)
							.fixedSize(horizontal: false, vertical: true)
					}
					if let toggleError { ErrorBanner(message: toggleError) }
					if let writeRestriction {
						Label("Schreibgeschützt · \(writeRestriction)", systemImage: "lock")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					} else if event.recurring == true {
						Text("Einzelne Vorkommen einer Serie können bearbeitet werden. Löschen ist hier nicht verfügbar.")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(DS.Space.xl)
			}
			.frame(maxHeight: 420)
			.fixedSize(horizontal: false, vertical: true)

			Divider()
			footer.padding(DS.Space.lg)
		}
		.frame(width: 420)
		.background(DS.card)
		.interactiveDismissDisabled(toggling)
	}

	private var header: some View {
		HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
			if isTask {
				if writeRestriction == nil {
					ItemTaskToggle(event: event) {
						toggling = true
						toggleError = nil
						await onToggle()
						toggleError = store.actionError
						toggling = false
					}
				} else {
					ItemTaskStatus(completed: isDone)
				}
			}
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				Text(event.summary)
					.font(.title3.weight(.semibold))
					.foregroundStyle(isDone ? DS.textSecondary : DS.textPrimary)
					.strikethrough(isDone)
					.accessibilityAddTraits(.isHeader)
					.accessibilityValue(isTask ? (isDone ? "Erledigt" : "Offen") : "")
				ItemCalendarLabel(name: event.calendarName, color: event.calendarColor,
				                  connection: calendar?.connectionName)
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
		}
	}

	private var metadata: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Label(dateText, systemImage: "calendar")
			if let location = event.location, !location.isEmpty {
				Label(location, systemImage: "mappin")
			}
			if event.recurring == true { Label("Serientermin", systemImage: "repeat") }
			if isTask, event.category != nil || event.overdue == true {
				HStack(spacing: DS.Space.sm) {
					if let category = event.category {
						Chip(text: category, color: Color(hex: event.categoryColor))
					}
					if event.overdue == true {
						Chip(text: "Überfällig", color: DS.danger, systemImage: "exclamationmark")
					}
				}
			}
		}
		.font(.callout)
		.foregroundStyle(DS.textSecondary)
	}

	private var footer: some View {
		HStack(spacing: DS.Space.sm) {
			if writeRestriction == nil && event.recurring != true {
				Button(role: .destructive) { onRequestDelete(event) } label: {
					Label("Löschen …", systemImage: "trash").labelStyle(.iconOnly)
				}
				.ghostButton()
				.help("Löschen …")
			}
			Spacer(minLength: 0)
			Button("Schließen") { dismiss() }
				.ghostButton()
				.foregroundStyle(DS.textSecondary)
				.keyboardShortcut(.cancelAction)
			if writeRestriction == nil {
				Button {
					if isTask && store.categories.isEmpty { Task { await store.loadCategories() } }
					onEdit(event)
				} label: {
					Text("Bearbeiten").padding(.horizontal, DS.Space.lg)
				}
				.primaryButton()
				.fixedSize()
				.keyboardShortcut(.defaultAction)
			}
		}
		.disabled(toggling)
	}

	private var dateText: String {
		if isTask {
			guard let dueDate = event.taskDueDate else { return "Ohne Fälligkeit" }
			let time: Date.FormatStyle.TimeStyle = event.dueMs == nil ? .omitted : .shortened
			return "Fällig am \(dueDate.formatted(date: .complete, time: time))"
		}
		let range = EventDraft(startMs: event.startMs, endMs: event.endMs, allDay: event.allDay)
		if event.allDay {
			let firstDay = range.start.formatted(date: .complete, time: .omitted)
			if range.dayKey == range.endDateKey { return "\(firstDay) · Ganztägig" }
			return "\(firstDay) bis \(range.end.formatted(date: .complete, time: .omitted)) · Ganztägig"
		}
		let start = EventItem.itemDate(event.startMs)
		let end = EventItem.itemDate(event.endMs)
		let first = start.formatted(date: .complete, time: .shortened)
		let last = end.formatted(date: Calendar.current.isDate(start, inSameDayAs: end) ? .omitted : .complete,
		                         time: .shortened)
		return "\(first) – \(last)"
	}
}
