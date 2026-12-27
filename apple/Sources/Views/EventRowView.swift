import HorizontKit
import SwiftUI

/// Eine Zeile pro Eintrag: Farbpunkt oder Haken, Titel, rechts die Uhrzeit.
/// Kalender und Kategorie stehen in der Farbe und im Hinweistext.
struct EventRowView: View {
	let event: EventItem
	/// Stelle in der Liste. Ist sie aufgeklappt, steht hier die Kachel.
	let slot: String
	/// Heute bereits beendeter Termin, der Titel tritt zurück.
	var isPast: Bool = false
	/// Datum unter dem Titel, für Listen über mehrere Tage.
	var dateText: String? = nil

	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@FocusState private var detailsFocused: Bool
	@State private var hovering = false

	private var isTask: Bool { event.kind == "task" }
	private var isDone: Bool { isTask && event.itemCompleted }
	private var isLate: Bool { isTask && !isDone && event.overdue == true }
	private var writeRestriction: String? { event.itemWriteRestriction(in: store.calendars) }

	var body: some View {
		if let editor = nav.editor, editor.slot == slot {
			EntryTile(editor: editor)
		} else {
			row
		}
	}

	private var row: some View {
		HStack(alignment: .top, spacing: 6) {
			Group {
				if !isTask {
					ItemColorDot(color: event.calendarColor)
				} else if writeRestriction == nil {
					ItemTaskToggle(event: event) { await store.toggleTask(event) }
				} else {
					ItemTaskStatus(completed: isDone)
				}
			}
			// Höhe einer einzeiligen Zeile: Der Punkt bleibt bei Umbruch an der ersten Zeile.
			.frame(width: 24, height: 36)
			Button {
				Task { await nav.open(event, slot: slot, store: store) }
			} label: {
				rowContent
			}
			.buttonStyle(.plain)
			.focused($detailsFocused)
			.accessibilityHint("Öffnet den Eintrag zum Bearbeiten")
		}
		.padding(.trailing, 6)
		.background(DS.rowHover.opacity(hovering || detailsFocused ? 1 : 0), in: rowShape)
		.overlay {
			if detailsFocused {
				rowShape.strokeBorder(DS.accent, lineWidth: 2).allowsHitTesting(false)
			}
		}
		// Punkt und Haken stehen bündig unter den Überschriften.
		.padding(.leading, -4)
		.onHover { hovering = $0 }
		.help(hint)
	}

	private var rowShape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.md) }

	private var hint: String {
		[event.calendarName, isTask ? event.category : event.location, writeRestriction]
			.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
	}

	private var rowContent: some View {
		HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
			VStack(alignment: .leading, spacing: DS.Space.xxs) {
				Text(event.summary)
					.font(DS.Typo.entry)
					.foregroundStyle(isDone || isPast ? DS.textTertiary : DS.textPrimary)
					.strikethrough(isDone)
					.lineLimit(2)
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
					.font(.system(size: 14).monospacedDigit())
					.foregroundStyle(isLate ? DS.danger : isPast ? DS.textTertiary : DS.textSecondary)
					.lineLimit(1)
					.fixedSize()
					.accessibilityLabel(timeAccessibilityText)
			}
		}
		.padding(.vertical, 9)
		.frame(minHeight: 36)
		.contentShape(Rectangle())
	}

	private var timeText: String {
		guard isTask else { return event.allDay ? "ganztägig" : Fmt.time(event.startMs) }
		if isLate, let date = event.taskDueDate { return "seit \(Self.shortDay(date))" }
		return event.dueMs.map(Fmt.time) ?? ""
	}

	/// Innerhalb der letzten Woche genügt der Wochentag.
	static func shortDay(_ date: Date) -> String {
		let days = Calendar.current.dateComponents([.day], from: date, to: .now).day ?? 0
		let style = days < 7
			? Date.FormatStyle.dateTime.weekday(.abbreviated)
			: Date.FormatStyle.dateTime.day().month(.abbreviated)
		return date.formatted(style.locale(Locale(identifier: "de_DE")))
	}

	private var timeAccessibilityText: String {
		guard isTask else { return event.allDay ? "Ganztägig" : "Beginn \(timeText)" }
		guard let date = event.taskDueDate else { return "Ohne Fälligkeit" }
		let time: Date.FormatStyle.TimeStyle = event.dueMs == nil ? .omitted : .shortened
		return "\(isLate ? "Überfällig seit" : "Fällig am") \(date.formatted(date: .long, time: time))"
	}
}
