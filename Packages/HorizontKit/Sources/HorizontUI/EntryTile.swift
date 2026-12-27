#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit

/// Aufgeklappter Eintrag: ersetzt die Zeile und lässt sich direkt bearbeiten.
/// Haken und Titel bleiben dort, wo sie in der Zeile standen. Ein Tipp daneben
/// speichert, „Abbrechen“ verwirft.
///
/// Ragt 10 Punkte über die Spalte hinaus; der Seitenrand muss das hergeben.
public struct EntryTile: View {
	private static let outset: CGFloat = 10
	static func scrollID(_ slot: String) -> String { "kachel.\(slot)" }
	/// Einzug bis zur Titelspalte: Rand, Haken und Abstand.
	private static let indent: CGFloat = 36

	@Bindable private var editor: EntryEditor

	@Environment(EntryEditing.self) private var editing
	@FocusState private var focus: Field?
	@State private var picksDue = false
	@State private var picksTime = false
	@State private var confirmsDelete = false

	private enum Field { case title, location }

	public init(editor: EntryEditor) {
		self.editor = editor
	}

	private var store: any EntryStore { editing.store }
	private var event: EventItem { editor.event }
	private var isTask: Bool { editor.isTask }
	private var calendar: CalendarView? { store.calendars.first { $0.id == event.calendarId } }
	private var writeRestriction: String? { event.itemWriteRestriction(in: store.calendars) }
	private var writable: Bool { writeRestriction == nil }

	public var body: some View {
		let shape = RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
		VStack(alignment: .leading, spacing: 0) {
			header
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				if isTask { taskFields } else { eventFields }
				notes
				footer
			}
			.padding(.leading, Self.indent)
			.padding(.trailing, DS.Space.md)
			.padding(.top, DS.Space.xs)
			.padding(.bottom, DS.Space.xs)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.background {
			OutsideTap { [editor] in
				// Gilt nur dieser Kachel, auch wenn inzwischen eine andere offen ist.
				Task { if editing.editor === editor { await editing.finish() } }
			}
		}
		.background {
			shape.fill(DS.cardElevated).shadow(color: .black.opacity(0.22), radius: 14, y: 6)
		}
		.overlay { shape.strokeBorder(DS.borderStrong).allowsHitTesting(false) }
		.padding(.horizontal, -Self.outset)
		// So hoch wie der Verlauf am unteren Rand, damit er die Kachel nicht anschneidet.
		.padding(.bottom, DS.Space.lg)
		.background { Color.clear.id(Self.scrollID(editor.slot)) }
		.onAppear { editor.shown = true }
		.onDisappear { editor.shown = false }
		.task {
			if store.calendars.isEmpty { await store.loadCalendars() }
			if isTask && store.categories.isEmpty { await store.loadCategories() }
		}
	}

	// MARK: – Titel

	private var header: some View {
		HStack(alignment: .top, spacing: 6) {
			Group {
				if !isTask {
					ItemColorDot(color: event.calendarColor)
				} else if writable {
					ItemTaskToggle(event: event, action: toggle)
				} else {
					ItemTaskStatus(completed: event.itemCompleted)
				}
			}
			.frame(width: 24, height: DS.touchTarget)
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				if writable {
					TextField("Titel", text: $editor.summary, prompt: dsPrompt("Titel"), axis: .vertical)
						.accessibilityLabel("Titel")
						.textFieldStyle(.plain)
						.lineLimit(1...3)
						.font(DS.Typo.entry)
						.foregroundStyle(DS.textPrimary)
						.tint(DS.accent)
						.focused($focus, equals: .title)
						.submitLabel(.done)
						// Mehrzeilige Felder kennen kein `onSubmit`: Return kommt als Umbruch an.
						.onChange(of: editor.summary) { old, new in
							// Autokorrektur liefert Wort und Umbruch in einem Schritt.
							let inserted = new.count == old.count + 1 && new.filter({ $0 != "\n" }) == old
							guard inserted || (new.hasSuffix("\n") && !old.hasSuffix("\n")) else { return }
							editor.summary = inserted ? old : new.trimmingCharacters(in: .newlines)
							submit()
						}
						.disabled(editor.saving)
						.accessibilityIdentifier("entry.title")
					Rectangle().fill(DS.accent).frame(height: 1)
				} else {
					Text(event.summary)
						.font(DS.Typo.entry)
						.foregroundStyle(DS.textPrimary)
						.textSelection(.enabled)
						.accessibilityIdentifier("entry.title")
				}
			}
			.padding(.top, 11)
		}
		.padding(.leading, 6)
		.padding(.trailing, DS.Space.md)
	}

	// MARK: – Aufgabe

	private var taskFields: some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: DS.Space.sm) {
				duePill
				categoryPill
			}
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				duePill
				categoryPill
			}
		}
		// Am Ganzen, weil `ViewThatFits` die Pillen doppelt aufbaut. Auf schmalen
		// Geräten macht das System daraus ein Blatt.
		.popover(isPresented: $picksDue) { duePicker }
	}

	private var dueText: String {
		guard editor.hasDueDate else { return "Ohne Fälligkeit" }
		let day = Self.dayText(editor.dueDate)
		return event.dueMs == nil ? day : "\(day), \(Self.timeText(editor.dueDate))"
	}

	private var isLate: Bool {
		guard editor.hasDueDate, !event.itemCompleted else { return false }
		if editor.dueDate == editor.originalDueDate && event.overdue == true { return true }
		return editor.dueDate < Calendar.current.startOfDay(for: .now)
	}

	@ViewBuilder private var duePill: some View {
		let label = pill("calendar", dueText, color: isLate ? DS.danger : DS.textPrimary)
		if writable {
			Button {
				focus = nil
				picksDue = true
			} label: { label }
				.buttonStyle(.plain)
				.disabled(editor.saving)
				.accessibilityLabel("Fälligkeit: \(dueText)")
				.accessibilityIdentifier("entry.due")
		} else {
			label.accessibilityIdentifier("entry.due")
		}
	}

	private var duePicker: some View {
		PickerSheet {
			if event.dueMs == nil {
				DatePicker("Fällig am", selection: Binding(
					get: { editor.dueDate },
					set: { editor.dueDate = $0; editor.hasDueDate = true }
				), displayedComponents: .date)
					.datePickerStyle(.graphical)
					.labelsHidden()
					.environment(\.locale, Fmt.german)
			} else {
				// Eine Frist mit Uhrzeit lässt sich hier nur entfernen.
				Text(dueText).font(.callout)
			}
			Button(editor.hasDueDate ? "Ohne Fälligkeit" : "Fällig: \(Self.dayText(editor.dueDate))") {
				editor.hasDueDate.toggle()
				picksDue = false
			}
			.frame(minHeight: DS.touchTarget)
		}
	}

	@ViewBuilder private var categoryPill: some View {
		let name = editor.category ?? (writable ? "Kategorie" : "Ohne Kategorie")
		let color = store.categories.first { $0.name == editor.category }?.color
			?? (editor.category == event.category ? event.categoryColor : nil)
		let label = HStack(spacing: DS.Space.xs) {
			if editor.category != nil { ItemColorDot(color: color) }
			Text(name).lineLimit(1)
		}
		.modifier(PillStyle(color: editor.category == nil ? DS.textSecondary : DS.textPrimary))
		if writable {
			Menu {
				Picker("Kategorie", selection: $editor.category) {
					Text("Ohne Kategorie").tag(Optional<String>.none)
					if let current = event.category, !store.categories.contains(where: { $0.name == current }) {
						Text(current).tag(Optional(current))
					}
					ForEach(store.categories, id: \.name) { category in
						Text(category.name).tag(Optional(category.name))
					}
				}
				.pickerStyle(.inline)
				.labelsHidden()
			} label: {
				label.padding(.vertical, 6).contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.padding(.vertical, -6)
			.disabled(editor.saving)
			.accessibilityLabel("Kategorie: \(editor.category ?? "ohne")")
			.accessibilityIdentifier("entry.category")
		} else {
			label.accessibilityIdentifier("entry.category")
		}
	}

	// MARK: – Termin

	private var timeRangeText: String {
		let draft = editor.draft
		let sameDay = Calendar.current.isDate(draft.start, inSameDayAs: draft.end)
		let first = Self.dayText(draft.start)
		if draft.allDay {
			return sameDay ? "\(first) · ganztägig" : "\(first) – \(Self.dayText(draft.end)) · ganztägig"
		}
		let end = sameDay ? Self.timeText(draft.end) : "\(Self.dayText(draft.end)), \(Self.timeText(draft.end))"
		return "\(first), \(Self.timeText(draft.start)) – \(end)"
	}

	@ViewBuilder private var eventFields: some View {
		let label = pill("clock", timeRangeText, color: DS.textPrimary)
		if writable {
			Button {
				focus = nil
				picksTime = true
			} label: { label }
				.buttonStyle(.plain)
				.disabled(editor.saving)
				.accessibilityLabel("Zeit: \(timeRangeText)")
				.accessibilityIdentifier("entry.time")
				.popover(isPresented: $picksTime) {
					PickerSheet { ItemTimeFields(draft: $editor.draft) }
				}
		} else {
			label.accessibilityIdentifier("entry.time")
		}
		if writable || !editor.location.isEmpty {
			HStack(spacing: DS.Space.xs) {
				Image(systemName: "mappin")
					.foregroundStyle(DS.textSecondary)
					.accessibilityHidden(true)
				if writable {
					TextField("Ort", text: $editor.location, prompt: dsPrompt("Ort"))
						.accessibilityLabel("Ort")
						.textFieldStyle(.plain)
						.foregroundStyle(DS.textPrimary)
						.tint(DS.accent)
						.focused($focus, equals: .location)
						.submitLabel(.done)
						.onSubmit(submit)
						.disabled(editor.saving)
						.accessibilityIdentifier("entry.location")
				} else {
					Text(editor.location)
						.foregroundStyle(DS.textPrimary)
						.textSelection(.enabled)
						.accessibilityIdentifier("entry.location")
				}
			}
			.font(.callout)
			.frame(minHeight: 32)
		}
	}

	// MARK: – Hinweise und Fußzeile

	@ViewBuilder private var notes: some View {
		if let description = event.description, !description.isEmpty {
			Text(description)
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
				.textSelection(.enabled)
				.lineLimit(6)
		}
		if let writeRestriction {
			hint("Schreibgeschützt · \(writeRestriction)", systemImage: "lock")
		} else if event.recurring == true {
			hint("Die Änderung gilt nur für dieses Vorkommen.", systemImage: "repeat")
		}
		if let error = editor.error {
			Text(error)
				.font(.callout)
				.foregroundStyle(DS.danger)
				.fixedSize(horizontal: false, vertical: true)
				.accessibilityIdentifier("entry.error")
		}
	}

	private var footer: some View {
		VStack(alignment: .leading, spacing: 0) {
			ItemCalendarLabel(name: event.calendarName, color: event.calendarColor,
			                  connection: calendar?.connectionName)
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textTertiary)
				.padding(.top, DS.Space.xs)
			HStack(spacing: DS.Space.sm) {
				if writable && event.recurring != true { deleteButton }
				Spacer(minLength: 0)
				if editor.saving {
					ProgressView()
						.controlSize(.small)
						.accessibilityLabel("Wird gespeichert")
				}
				Button(writable ? "Abbrechen" : "Schließen") { editing.cancel() }
					.foregroundStyle(DS.textSecondary)
					.keyboardShortcut(.cancelAction)
					// Während des Speicherns bliebe ein Fehlschlag sonst unbemerkt.
					.disabled(editor.saving)
					.frame(minHeight: DS.touchTarget)
					.accessibilityIdentifier("entry.cancel")
				if writable {
					Button("Fertig", action: submit)
						.fontWeight(.semibold)
						.foregroundStyle(DS.accent)
						.disabled(editor.saving)
						.frame(minHeight: DS.touchTarget)
						.padding(.leading, DS.Space.md)
						.accessibilityIdentifier("entry.done")
				}
			}
			.font(.callout)
			.buttonStyle(.plain)
			// Große Schrift: kleiner werden statt mitten im Wort zu trennen.
			.lineLimit(1)
			.minimumScaleFactor(0.6)
		}
	}

	private var deleteButton: some View {
		Button {
			focus = nil
			confirmsDelete = true
		} label: {
			Image(systemName: "trash")
				.foregroundStyle(DS.textSecondary)
				.frame(width: DS.touchTarget, height: DS.touchTarget, alignment: .leading)
				.contentShape(Rectangle())
		}
		.disabled(editor.saving)
		.accessibilityLabel("Löschen")
		.accessibilityIdentifier("entry.delete")
		.confirmationDialog("„\(event.summary)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
			Button("Löschen", role: .destructive, action: delete)
			Button("Abbrechen", role: .cancel) {}
		} message: {
			Text("Der Eintrag wird auch im Kalender gelöscht.")
		}
	}

	private func hint(_ text: String, systemImage: String) -> some View {
		Label(text, systemImage: systemImage)
			.font(DS.Typo.meta)
			.foregroundStyle(DS.textSecondary)
			.fixedSize(horizontal: false, vertical: true)
	}

	private func pill(_ icon: String, _ text: String, color: Color) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
			Image(systemName: icon).accessibilityHidden(true)
			Text(text)
				.lineLimit(2)
				.multilineTextAlignment(.leading)
		}
		.modifier(PillStyle(color: color))
	}

	private static func dayText(_ date: Date) -> String {
		if Calendar.current.isDateInToday(date) { return "Heute" }
		return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Fmt.german))
	}

	private static func timeText(_ date: Date) -> String {
		date.formatted(.dateTime.hour().minute().locale(Fmt.german))
	}

	// MARK: – Abläufe

	private func submit() {
		focus = nil
		Task { await editing.finish() }
	}

	private func toggle() async {
		guard await editing.finish() else { return }
		let current = store.home?.panels.flatMap(\.days).flatMap(\.events).first { $0.id == event.id }
		await store.toggleTask(current ?? event)
	}

	private func delete() {
		let current = editor
		Task {
			if await current.delete(store), editing.editor === current { editing.cancel() }
		}
	}
}

// MARK: – Tipp daneben

private struct OutsideTap: UIViewRepresentable {
	let action: @MainActor () -> Void

	func makeUIView(context: Context) -> OutsideTapView { OutsideTapView() }
	func updateUIView(_ view: OutsideTapView, context: Context) { view.action = action }
	static func dismantleUIView(_ view: OutsideTapView, coordinator: ()) { view.detach() }
}

private final class OutsideTapView: WindowGestureView {
	var action: (@MainActor () -> Void)?

	override func makeRecognizer() -> UIGestureRecognizer {
		let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
		tap.cancelsTouchesInView = false
		return tap
	}

	@objc private func tapped() { action?() }

	func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
		sharesSurface(with: touch.view) && !visibleArea.contains(touch.location(in: self))
	}

	/// Nichts verzögern oder blockieren: Der Tipp wirkt auch dort, wo er landet.
	override func gestureRecognizer(_ recognizer: UIGestureRecognizer,
	                                shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
		true
	}
}
#endif
