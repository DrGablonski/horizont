import HorizontKit
import SwiftUI

extension CalendarView {
	var itemWriteRestriction: String? {
		if writeDisabled { return "Schreibschutz in den Einstellungen aktiviert." }
		if !writable { return "Die Kalenderverbindung gewährt nur Lesezugriff." }
		return nil
	}
}

extension AppStore {
	/// Kalender, in die neue Aufgaben oder Termine geschrieben werden können.
	func entryCalendars(forTasks tasks: Bool) -> [CalendarView] {
		let component = tasks ? "VTODO" : "VEVENT"
		return calendars.filter { calendar in
			!calendar.hidden && calendar.itemWriteRestriction == nil
				&& (calendar.supportedComponents.isEmpty
					|| calendar.supportedComponents.contains { $0.uppercased() == component })
		}
	}

	/// Standardkalender, sonst der einzige der Hauptverbindung.
	func suggestedCalendar(forTasks tasks: Bool) -> CalendarView? {
		let eligible = entryCalendars(forTasks: tasks)
		let primary = eligible.filter { $0.role == "primary" }
		return eligible.first(where: \.isDefault) ?? (primary.count == 1 ? primary.first : nil)
	}
}

extension EventItem {
	func itemWriteRestriction(in calendars: [CalendarView]) -> String? {
		guard let calendar = calendars.first(where: { $0.id == calendarId }) else {
			return "Schreibrechte für diesen Kalender sind derzeit nicht verfügbar."
		}
		return calendar.itemWriteRestriction
	}

	var taskDueDate: Date? {
		if let dueMs { return Self.itemDate(dueMs) }
		return dueKey.flatMap(Fmt.dayKey)
	}

	var itemCompleted: Bool { completed ?? (completedAt != nil) }

	static func itemDate(_ milliseconds: Int) -> Date {
		Date(timeIntervalSince1970: Double(milliseconds) / 1000)
	}
}

struct ItemTaskStatus: View {
	let completed: Bool

	var body: some View {
		Image(systemName: completed ? "checkmark.circle.fill" : "circle")
			.font(.system(size: 17))
			.foregroundStyle(completed ? DS.success : DS.textSecondary)
			.accessibilityHidden(true)
	}
}

struct ItemTaskToggle: View {
	let event: EventItem
	var showsTitle = false
	let action: () async -> Void

	@State private var toggling = false
	@FocusState private var focused: Bool

	private var title: String { event.itemCompleted ? "Wieder öffnen" : "Abhaken" }

	var body: some View {
		Button(action: toggle) {
			HStack(spacing: DS.Space.sm) {
				ItemTaskStatus(completed: event.itemCompleted)
				if showsTitle { Text(title) }
			}
			.frame(minWidth: 24, minHeight: 24)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.focused($focused)
		.overlay {
			if focused {
				RoundedRectangle(cornerRadius: DS.Radius.sm)
					.strokeBorder(DS.accent, lineWidth: 2)
					.allowsHitTesting(false)
			}
		}
		.disabled(toggling)
		.help(title)
		.accessibilityLabel("\(title): \(event.summary)")
		.accessibilityValue(event.itemCompleted ? "Erledigt" : "Offen")
	}

	private func toggle() {
		guard !toggling else { return }
		toggling = true
		Task {
			await action()
			toggling = false
		}
	}
}
