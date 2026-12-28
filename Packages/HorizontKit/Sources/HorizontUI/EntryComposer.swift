#if canImport(UIKit) && os(iOS)
import HorizontKit
import Observation
import SwiftUI

/// Eingabezeile „Aufgabe oder Termin“. Ohne Uhrzeit entsteht eine Aufgabe, mit
/// Uhrzeit ein Termin. Alles Weitere (Ort, Serie) steht im Editor der App.
public struct EntryComposer: View {
	/// Angefangene Eingabe für den vollen Editor.
	public struct Request: Equatable, Sendable {
		public let title: String
		/// Tag, bei Terminen samt Uhrzeit. nil: Aufgabe ohne Fälligkeit.
		public let date: Date?
		public let isEvent: Bool
		/// `date` trägt eine bewusst gewählte Uhrzeit.
		var hasTime = true
	}

	/// Angefangene Eingabe. Liegt sie außerhalb der Ansicht, übersteht sie deren Abbau.
	@MainActor
	@Observable
	public final class Draft {
		var text = ""
		/// Ohne eigene Auswahl gilt `targetDay`, auch wenn die App über Mitternacht offen bleibt.
		var pickedDay: Date?
		var undated = false
		var time: Date?

		public init() {}
	}

	private let store: any EntryStore
	private let targetDay: Date
	private let onCreated: ((Date?) -> Void)?
	private let onMore: ((Request) -> Void)?

	@Environment(\.horizontalSizeClass) private var horizontal
	@FocusState private var focused: Bool
	@State private var draft: Draft
	@State private var picksDay = false
	@State private var picksTime = false
	@State private var choosesCalendar = false
	@State private var saving = false
	@State private var error: String?

	/// - Parameters:
	///   - targetDay: Vorgabe, z. B. der gewählte Kalendertag.
	///   - onCreated: Tag des neuen Eintrags, um dorthin zu blättern.
	///   - onMore: Öffnet den vollen Editor. Ohne ihn gibt es „Mehr“ nicht.
	public init(store: any EntryStore, targetDay: Date = .now, draft: Draft? = nil,
	            onCreated: ((Date?) -> Void)? = nil, onMore: ((Request) -> Void)? = nil) {
		self.store = store
		self.targetDay = targetDay
		self.onCreated = onCreated
		self.onMore = onMore
		_draft = State(initialValue: draft ?? Draft())
	}

	private var text: String {
		get { draft.text }
		nonmutating set { draft.text = newValue }
	}
	private var pickedDay: Date? {
		get { draft.pickedDay }
		nonmutating set { draft.pickedDay = newValue }
	}
	private var undated: Bool {
		get { draft.undated }
		nonmutating set { draft.undated = newValue }
	}
	private var time: Date? {
		get { draft.time }
		nonmutating set { draft.time = newValue }
	}
	private var title: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
	private var isTask: Bool { time == nil }
	private var standardDay: Date { Calendar.current.startOfDay(for: targetDay) }
	private var day: Date? { undated ? nil : pickedDay ?? standardDay }
	private var compact: Bool { horizontal != .regular }
	/// Schmal ist beim Tippen kein Platz neben dem Feld, dann stehen Datum und Zeit darunter.
	private var secondRow: Bool { compact && (focused || !title.isEmpty) }

	public var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			if let error { ErrorBanner(message: error) }
			field
		}
		// Wie eine Werkzeugleiste: Größer passt die Zeile nicht über die Tastatur.
		.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
		.fixedSize(horizontal: false, vertical: true)
		.popover(isPresented: $picksTime) { timePicker }
		// Ein Tipp auf einen anderen Kalendertag gilt auch hier.
		.onChange(of: standardDay) { pick(nil) }
		.task { if store.calendars.isEmpty { await store.loadCalendars() } }
	}

	private var field: some View {
		VStack(spacing: 0) {
			HStack(spacing: compact ? DS.Space.sm : DS.Space.md) {
				Image(systemName: "plus")
					.foregroundStyle(DS.accent)
					.accessibilityHidden(true)
				TextField("Aufgabe oder Termin", text: Bindable(draft).text, prompt: dsPrompt("Aufgabe oder Termin"))
					.accessibilityLabel("Aufgabe oder Termin")
					.textFieldStyle(.plain)
					.foregroundStyle(DS.textPrimary)
					.tint(DS.accent)
					.focused($focused)
					.submitLabel(.done)
					.onSubmit(create)
					.disabled(saving)
					.accessibilityIdentifier("home.composer")
				if !compact {
					if !title.isEmpty { moreButton }
					dayButton
					timeButton
				} else if !secondRow {
					dayButton
					timeButton
				}
				if !title.isEmpty { createButton }
			}
			.frame(minHeight: 48)
			if secondRow {
				HStack(spacing: DS.Space.lg) {
					dayButton
					timeButton
					Spacer(minLength: 0)
					if !title.isEmpty { moreButton }
				}
			}
		}
		.buttonStyle(.plain)
		.composerField(focused: focused)
		.onTapGesture { focused = true }
		.popover(isPresented: $picksDay) { dayPicker }
		.confirmationDialog("In welchen Kalender?", isPresented: $choosesCalendar, titleVisibility: .visible) {
			ForEach(store.entryCalendars(forTasks: isTask)) { calendar in
				Button(calendar.connectionName.map { "\(calendar.name) · \($0)" } ?? calendar.name) {
					save(calendar.id)
				}
			}
			Button("Abbrechen", role: .cancel) {}
		}
	}

	private var createButton: some View {
		Button(action: create) {
			Group {
				if saving {
					ProgressView().controlSize(.small).tint(DS.onAccent)
				} else {
					Image(systemName: "arrow.up").font(.body.weight(.semibold))
				}
			}
			.foregroundStyle(DS.onAccent)
			.frame(width: 32, height: 32)
			.background(DS.accent, in: Circle())
			.frame(width: DS.touchTarget, height: DS.touchTarget)
			.contentShape(Rectangle())
		}
		.padding(.trailing, -DS.Space.md)
		.disabled(saving)
		.accessibilityLabel(isTask ? "Aufgabe anlegen" : "Termin anlegen")
		.accessibilityIdentifier("composer.create")
	}

	@ViewBuilder private var moreButton: some View {
		if let onMore {
			Button("Mehr …") {
				onMore(request)
				reset()
				focused = false
			}
			.font(.callout)
			.foregroundStyle(DS.textSecondary)
			.frame(minHeight: DS.touchTarget)
			.accessibilityIdentifier("composer.more")
		}
	}

	private var dayButton: some View {
		let label = day.map(Fmt.relativeDay) ?? "Ohne Datum"
		return Button {
			picksDay = true
		} label: {
			pickerLabel("calendar", value: label, active: day != nil)
		}
		.accessibilityLabel("Datum: \(label)")
		.accessibilityIdentifier("composer.day")
	}

	private var timeButton: some View {
		let value = time.map { $0.formatted(.dateTime.hour().minute().locale(Fmt.german)) }
		return Button {
			if time == nil { suggestTime() }
			picksTime = true
		} label: {
			pickerLabel("clock", value: value, active: time != nil)
		}
		.accessibilityLabel(value.map { "Uhrzeit: \($0)" } ?? "Uhrzeit setzen")
		.accessibilityHint("Mit Uhrzeit wird der Eintrag ein Termin")
		.accessibilityIdentifier("composer.time")
	}

	private var dayPicker: some View {
		PickerSheet {
			DatePicker("Datum", selection: Binding(get: { day ?? .now }, set: { pick($0) }), displayedComponents: .date)
				.datePickerStyle(.graphical)
				.labelsHidden()
				.environment(\.locale, Fmt.german)
			Button(undated ? Fmt.relativeDay(standardDay) : "Ohne Datum") {
				if undated {
					pick(nil)
				} else {
					// Eine Uhrzeit setzt immer einen Tag voraus.
					undated = true
					time = nil
				}
				picksDay = false
			}
			.frame(minHeight: DS.touchTarget)
		}
	}

	private var timePicker: some View {
		PickerSheet {
			DatePicker("Uhrzeit", selection: Binding(get: { time ?? .now }, set: { time = $0 }), displayedComponents: .hourAndMinute)
				.datePickerStyle(.wheel)
				.labelsHidden()
				.environment(\.locale, Fmt.german)
			Button("Ohne Uhrzeit") {
				time = nil
				picksTime = false
			}
			.frame(minHeight: DS.touchTarget)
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
			if let value { Text(value).font(.callout.monospacedDigit()).lineLimit(1) }
		}
		.foregroundStyle(active ? DS.accent : DS.textSecondary)
		.fixedSize()
		.frame(minWidth: 24, minHeight: DS.touchTarget)
		.contentShape(Rectangle())
	}

	/// Beginn eines Termins: gewählter Tag samt Uhrzeit.
	private var moment: Date {
		let base = day ?? .now
		guard let time else { return base }
		let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
		return Calendar.current.date(
			bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: base) ?? base
	}

	private var request: Request {
		Request(title: title, date: isTask ? day : moment, isEvent: !isTask)
	}

	private func create() {
		guard !saving, !title.isEmpty else { return }
		error = nil
		Task {
			if store.calendars.isEmpty { await store.loadCalendars() }
			if let calendar = store.suggestedCalendar(forTasks: isTask) {
				save(calendar.id)
			} else if let onMore {
				// Ohne eindeutigen Kalender entscheidet der Nutzer im Editor.
				onMore(request)
				reset()
			} else if !store.entryCalendars(forTasks: isTask).isEmpty {
				choosesCalendar = true
			} else {
				error = store.calendars.isEmpty
					? "Die Kalender konnten nicht geladen werden."
					: "Kein beschreibbarer Kalender verfügbar."
			}
		}
	}

	private func save(_ calendarId: String) {
		guard !saving, !title.isEmpty else { return }
		let summary = title, moment = moment, isTask = isTask, dueDay = day
		saving = true
		Task {
			let failure: String?
			if isTask {
				failure = await store.createTask(
					summary: summary, calendarId: calendarId, category: nil,
					dueKey: dueDay.map { Fmt.dayKeyFormatter.string(from: $0) })
			} else {
				let draft = EventDraft(start: moment, calendar: .current)
				failure = await store.createEvent(
					summary: summary, calendarId: calendarId, dayKey: draft.dayKey, allDay: false,
					startMs: draft.startMs, endMs: draft.endMs, endDateKey: nil,
					recurrence: nil, location: nil)
			}
			saving = false
			if let failure {
				error = failure
			} else {
				reset()
				onCreated?(isTask ? dueDay : moment)
			}
		}
	}

	private func reset() {
		text = ""
		error = nil
		pick(nil)
		time = nil
	}
}
#endif
