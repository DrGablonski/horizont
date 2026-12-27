#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

/// Eine Zeile pro Eintrag: Farbpunkt oder Haken, Titel, rechts die Uhrzeit.
/// Antippen klappt sie zur `EntryTile` auf. Braucht `.entryEditing(_:)` darüber.
public struct EntryRow: View {
	private let event: EventItem
	/// Stelle in der Liste, siehe `EntryEditing.slot`.
	private let slot: String
	/// Heute bereits beendeter Termin, der Titel tritt zurück.
	private let isPast: Bool
	/// Datum unter dem Titel, für Listen über mehrere Tage.
	private let dateText: String?

	@Environment(EntryEditing.self) private var editing
	@State private var confirmsDelete = false

	public init(event: EventItem, slot: String, isPast: Bool = false, dateText: String? = nil) {
		self.event = event
		self.slot = slot
		self.isPast = isPast
		self.dateText = dateText
	}

	private var isTask: Bool { event.kind == "task" }
	private var isDone: Bool { isTask && event.itemCompleted }
	private var isLate: Bool { isTask && !isDone && event.overdue == true }
	private var writeRestriction: String? { event.itemWriteRestriction(in: editing.store.calendars) }

	public var body: some View {
		// Die ID sitzt am gemeinsamen Behälter: Trügen Zeile und Kachel sie selbst,
		// hielte ein `LazyVStack` beide für dieselbe Ansicht und tauschte nicht.
		VStack(alignment: .leading, spacing: 0) {
			if let editor = editing.editor, editor.slot == slot {
				EntryTile(editor: editor)
			} else {
				row
			}
		}
		.id(slot)
	}

	private var row: some View {
		HStack(alignment: .top, spacing: 6) {
			Group {
				if !isTask {
					ItemColorDot(color: event.calendarColor)
				} else if writeRestriction == nil {
					ItemTaskToggle(event: event) { await editing.store.toggleTask(event) }
				} else {
					ItemTaskStatus(completed: isDone)
				}
			}
			// Höhe einer einzeiligen Zeile: Der Punkt bleibt bei Umbruch an der ersten Zeile.
			.frame(width: 24, height: DS.touchTarget)
			Button {
				Task { await editing.open(event, slot: slot) }
			} label: {
				rowContent
			}
			.buttonStyle(HoverableRowStyle())
			.accessibilityHint("Öffnet den Eintrag zum Bearbeiten")
		}
		// Punkt und Haken stehen bündig unter den Überschriften.
		.padding(.leading, -4)
		.contextMenu { menu }
		.confirmationDialog("„\(event.summary)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
			Button("Löschen", role: .destructive, action: delete)
			Button("Abbrechen", role: .cancel) {}
		} message: {
			Text("Der Eintrag wird auch im Kalender gelöscht.")
		}
	}

	/// Dieselben Aktionen wie Haken, Antippen und Papierkorb der Kachel.
	@ViewBuilder private var menu: some View {
		if isTask && writeRestriction == nil {
			Button(isDone ? "Wieder öffnen" : "Abhaken", systemImage: isDone ? "circle" : "checkmark.circle") {
				Task { await editing.store.toggleTask(event) }
			}
		}
		Button("Bearbeiten", systemImage: "pencil") {
			Task { await editing.open(event, slot: slot) }
		}
		if writeRestriction == nil && event.recurring != true {
			Button("Löschen …", systemImage: "trash", role: .destructive) { confirmsDelete = true }
		}
	}

	private func delete() {
		let store = editing.store
		Task {
			if let failure = await store.deleteEntry(event) {
				editing.failure = "„\(event.summary)“ wurde nicht gelöscht. \(failure)"
			}
		}
	}

	private var rowContent: some View {
		HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
			VStack(alignment: .leading, spacing: DS.Space.xxs) {
				Text(event.summary)
					.font(DS.Typo.entry)
					.foregroundStyle(isDone || isPast ? DS.textTertiary : DS.textPrimary)
					.strikethrough(isDone)
					.lineLimit(2)
					.multilineTextAlignment(.leading)
					.accessibilityValue(isTask ? (isDone ? "Erledigt" : "Offen") : "")
				if let dateText {
					Text(dateText)
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
				}
			}
			.layoutPriority(1)
			Spacer(minLength: 0)
			if !timeText.isEmpty {
				Text(timeText)
					.font(.subheadline.monospacedDigit())
					.foregroundStyle(isLate ? DS.danger : isPast ? DS.textTertiary : DS.textSecondary)
					.lineLimit(1)
					.fixedSize()
					.accessibilityLabel(timeAccessibilityText)
			}
		}
		.padding(.vertical, 11)
		.frame(minHeight: DS.touchTarget)
		.contentShape(Rectangle())
	}

	private var timeText: String {
		guard isTask else { return event.allDay ? "ganztägig" : Fmt.time(event.startMs) }
		if isLate, let date = event.taskDueDate { return "seit \(Self.shortDay(date))" }
		return event.dueMs.map(Fmt.time) ?? ""
	}

	/// Innerhalb der letzten Woche genügt der Wochentag.
	private static func shortDay(_ date: Date) -> String {
		let days = Calendar.current.dateComponents([.day], from: date, to: .now).day ?? 0
		let style = days < 7
			? Date.FormatStyle.dateTime.weekday(.abbreviated)
			: Date.FormatStyle.dateTime.day().month(.abbreviated)
		return date.formatted(style.locale(Fmt.german))
	}

	private var timeAccessibilityText: String {
		guard isTask else { return event.allDay ? "Ganztägig" : "Beginn \(timeText)" }
		guard let date = event.taskDueDate else { return "Ohne Fälligkeit" }
		let time: Date.FormatStyle.TimeStyle = event.dueMs == nil ? .omitted : .shortened
		return "\(isLate ? "Überfällig seit" : "Fällig am") \(date.formatted(date: .long, time: time))"
	}
}
#endif
