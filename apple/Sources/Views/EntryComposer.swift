import HorizontKit
import SwiftUI

/// Eingabezeile der Startseite. Ohne Uhrzeit entsteht eine Aufgabe, mit Uhrzeit
/// ein Termin. Alles Weitere (Ort, Serie, anderer Kalender) steht im Editor.
struct EntryComposer: View {
	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@FocusState private var focused: Bool

	@State private var text = ""
	@State private var day: Date?
	@State private var time: Date?
	@State private var picksDay = false
	@State private var picksTime = false
	@State private var saving = false

	private var title: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
	private var isTask: Bool { time == nil }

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
		.padding(.horizontal, DS.Space.lg)
		.frame(height: 44)
		.background(DS.fillSubtle, in: shape)
		.overlay(shape.strokeBorder(focused ? DS.accent : DS.borderStrong))
		.contentShape(shape)
		.onTapGesture { focused = true }
	}

	/// Capsule zeichnet mit Kontur an den Enden kleine Striche.
	private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .circular) }

	private var dayButton: some View {
		Button {
			if day == nil { day = Calendar.current.startOfDay(for: .now) }
			picksDay = true
		} label: {
			pickerLabel("calendar", value: day.map(Self.dayLabel))
		}
		.help("Datum")
		.accessibilityLabel(day.map { "Datum: \(Self.dayLabel($0))" } ?? "Datum setzen")
		.popover(isPresented: $picksDay, arrowEdge: .top) {
			VStack(spacing: DS.Space.sm) {
				DatePicker("Datum", selection: Binding(get: { day ?? .now }, set: { day = $0 }), displayedComponents: .date)
					.datePickerStyle(.graphical)
					.labelsHidden()
				Button("Ohne Datum") {
					day = nil
					picksDay = false
				}
			}
			.padding(DS.Space.md)
		}
	}

	private var timeButton: some View {
		Button {
			if time == nil { time = Calendar.current.dateInterval(of: .hour, for: .now)?.end }
			picksTime = true
		} label: {
			pickerLabel("clock", value: time.map { $0.formatted(date: .omitted, time: .shortened) })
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

	private func pickerLabel(_ icon: String, value: String?) -> some View {
		HStack(spacing: DS.Space.xs) {
			Image(systemName: icon)
			if let value { Text(value).font(.callout.monospacedDigit()) }
		}
		.foregroundStyle(value == nil ? DS.textSecondary : DS.accent)
		.frame(minWidth: 20, minHeight: 28)
		.contentShape(Rectangle())
	}

	private static func dayLabel(_ day: Date) -> String {
		if Calendar.current.isDateInToday(day) { return "Heute" }
		if Calendar.current.isDateInTomorrow(day) { return "Morgen" }
		return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "de_DE")))
	}

	/// Gewählter Tag samt Uhrzeit, ohne Datum gilt heute.
	private var moment: Date {
		let base = day ?? .now
		guard let time else { return base }
		let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
		return Calendar.current.date(
			bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: base) ?? base
	}

	private func openEditor() {
		nav.sheet = .create(event: !isTask, date: moment, title: title, exactTime: !isTask)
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
				// Außerhalb von „Jetzt“ wäre der neue Eintrag nicht zu sehen.
				let today = Calendar.current.startOfDay(for: .now)
				let target = Calendar.current.startOfDay(for: moment)
				if let end = Calendar.current.date(byAdding: .day, value: 2, to: today),
				   nav.period != .now || target > end || target < today {
					nav.createdDate = target
				}
			}
			focused = true
		}
	}

	private func reset() {
		text = ""
		day = nil
		time = nil
	}
}
