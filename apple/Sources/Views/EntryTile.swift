import AppKit
import HorizontKit
import SwiftUI

/// Aufgeklappter Eintrag: ersetzt die Zeile und lässt sich direkt bearbeiten.
/// Haken und Titel bleiben dort, wo sie in der Zeile standen.
struct EntryTile: View {
	/// So weit steht die Kachel seitlich über die Spalte hinaus.
	private static let outset: CGFloat = 10
	/// Einzug bis zur Titelspalte: Rand, Haken und Abstand.
	private static let indent: CGFloat = 36
	private static let german = Locale(identifier: "de_DE")

	@Bindable var editor: EntryEditor

	@Environment(AppStore.self) private var store
	@Environment(MacNavigation.self) private var nav
	@FocusState private var titleFocused: Bool
	@State private var picksDue = false
	@State private var picksTime = false

	private var event: EventItem { editor.event }
	private var isTask: Bool { editor.isTask }
	private var calendar: CalendarView? { store.calendars.first { $0.id == event.calendarId } }
	private var writeRestriction: String? { event.itemWriteRestriction(in: store.calendars) }
	private var writable: Bool { writeRestriction == nil }

	var body: some View {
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
			.padding(.bottom, DS.Space.sm)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.background {
			EntryEventMonitor(onOutside: leaveByClick, onEscape: cancel, onClose: close)
		}
		.background {
			shape.fill(DS.cardElevated).shadow(color: .black.opacity(0.22), radius: 14, y: 6)
		}
		.overlay { shape.strokeBorder(DS.borderStrong).allowsHitTesting(false) }
		.padding(.horizontal, -Self.outset)
		// So hoch wie der Verlauf am unteren Rand, damit er die Kachel nicht anschneidet.
		.padding(.bottom, DS.Space.lg)
		.id(editor.slot)
		.onAppear { editor.shown = true }
		.onDisappear { editor.shown = false }
		.task(id: writable) { await focusTitle() }
		.task {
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
			.frame(width: 24, height: 36)
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				if writable {
					TextField("Titel", text: $editor.summary, prompt: dsPrompt("Titel"), axis: .vertical)
						.textFieldStyle(.plain)
						.lineLimit(1...3)
						.font(DS.Typo.entry)
						.foregroundStyle(DS.textPrimary)
						.focused($titleFocused)
						.onSubmit(submit)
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
			.padding(.top, 9)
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
		// Am Ganzen, weil `ViewThatFits` die Pillen doppelt aufbaut.
		.popover(isPresented: $picksDue, arrowEdge: .bottom) { duePicker }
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
			Button { picksDue = true } label: { label }
				.buttonStyle(.plain)
				.disabled(editor.saving)
				.accessibilityLabel("Fälligkeit: \(dueText)")
				.accessibilityIdentifier("entry.due")
		} else {
			label.accessibilityIdentifier("entry.due")
		}
	}

	private var duePicker: some View {
		VStack(spacing: DS.Space.sm) {
			if event.dueMs == nil {
				DatePicker("Fällig am", selection: Binding(
					get: { editor.dueDate },
					set: { editor.dueDate = $0; editor.hasDueDate = true }
				), displayedComponents: .date)
					.datePickerStyle(.graphical)
					.labelsHidden()
			} else {
				// Eine Frist mit Uhrzeit lässt sich hier nur entfernen.
				Text(dueText).font(.callout)
			}
			Button(editor.hasDueDate ? "Ohne Fälligkeit" : "Fällig: \(Self.dayText(editor.dueDate))") {
				editor.hasDueDate.toggle()
				picksDue = false
			}
		}
		.padding(DS.Space.md)
	}

	@ViewBuilder private var categoryPill: some View {
		let name = editor.category ?? "Kategorie"
		let color = store.categories.first { $0.name == editor.category }?.color
			?? (editor.category == event.category ? event.categoryColor : nil)
		// Menüs zeichnen auf macOS nur Text, Punkt und Fläche liegen deshalb außen.
		HStack(spacing: DS.Space.xs) {
			if editor.category != nil { ItemColorDot(color: color) }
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
					Text(name)
				}
				.menuStyle(.button)
				.buttonStyle(.plain)
				.menuIndicator(.hidden)
				.fixedSize()
				.disabled(editor.saving)
				.accessibilityLabel("Kategorie: \(editor.category ?? "ohne")")
				.accessibilityIdentifier("entry.category")
			} else {
				Text(editor.category ?? "Ohne Kategorie")
					.accessibilityIdentifier("entry.category")
			}
		}
		.modifier(PillStyle(color: editor.category == nil ? DS.textSecondary : DS.textPrimary))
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
			Button { picksTime = true } label: { label }
				.buttonStyle(.plain)
				.disabled(editor.saving)
				.accessibilityLabel("Zeit: \(timeRangeText)")
				.accessibilityIdentifier("entry.time")
				.popover(isPresented: $picksTime, arrowEdge: .bottom) {
					VStack(alignment: .leading, spacing: DS.Space.md) {
						ItemTimeFields(draft: $editor.draft)
					}
					.padding(DS.Space.lg)
					.frame(width: 340)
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
						.textFieldStyle(.plain)
						.foregroundStyle(DS.textPrimary)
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
		}
	}

	private var footer: some View {
		HStack(spacing: DS.Space.sm) {
			ItemCalendarLabel(name: event.calendarName, color: event.calendarColor,
			                  connection: calendar?.connectionName)
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textTertiary)
			Spacer(minLength: 0)
			if editor.saving {
				ProgressView()
					.controlSize(.small)
					.accessibilityLabel("Wird gespeichert")
			} else if writable && event.recurring != true {
				Button(role: .destructive) { nav.deleteCandidate = event } label: {
					Label("Löschen …", systemImage: "trash").labelStyle(.iconOnly)
				}
				.ghostButton()
				.foregroundStyle(DS.textSecondary)
				.help("Löschen …")
				.accessibilityIdentifier("entry.delete")
			}
		}
		.frame(minHeight: 28)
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
		return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(german))
	}

	private static func timeText(_ date: Date) -> String {
		date.formatted(.dateTime.hour().minute().locale(german))
	}

	// MARK: – Abläufe

	/// Fokus ins Titelfeld, Cursor ans Ende. macOS markiert sonst alles.
	private func focusTitle() async {
		guard writable else { return }
		for _ in 0..<10 {
			titleFocused = true
			do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
			let fields = NSApp.windows.compactMap { $0.firstResponder as? NSTextView }
			if let field = fields.first(where: { $0.string == editor.summary && $0.selectedRange().length > 0 }) {
				field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
				return
			}
		}
	}

	private func submit() {
		Task { await nav.finishEditing(store) }
	}

	private func toggle() async {
		guard await nav.finishEditing(store) else { return }
		let current = store.home?.panels.flatMap(\.days).flatMap(\.events).first { $0.id == event.id }
		await store.toggleTask(current ?? event)
	}

	/// Erst nach dem Loslassen speichern: Klappte die Kachel schon beim Drücken zu,
	/// rutschte das Ziel unter dem Zeiger weg und der Klick ginge ins Leere.
	private func leaveByClick() {
		let current = editor
		Task {
			repeat {
				try? await Task.sleep(for: .milliseconds(80))
			} while NSEvent.pressedMouseButtons & 1 != 0
			if nav.editor === current { await nav.finishEditing(store) }
		}
	}

	private func cancel() {
		// Während des Speicherns bliebe ein Fehlschlag sonst unbemerkt.
		if !editor.saving { nav.cancelEditing() }
	}

	private func close() {
		Task { await nav.leaveEditor(store) }
	}
}

private struct PillStyle: ViewModifier {
	let color: Color

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: 13, style: .circular)
		content
			.font(.system(size: 13))
			.foregroundStyle(color)
			.padding(.horizontal, 10)
			.padding(.vertical, 5)
			.frame(minHeight: 26)
			.background(DS.fillSubtle, in: shape)
			.contentShape(shape)
	}
}

// MARK: – Klicks daneben und Esc

private struct EntryEventMonitor: NSViewRepresentable {
	let onOutside: @MainActor () -> Void
	let onEscape: @MainActor () -> Void
	let onClose: @MainActor () -> Void

	func makeNSView(context: Context) -> EntryEventView { EntryEventView() }

	func updateNSView(_ view: EntryEventView, context: Context) {
		view.onOutside = onOutside
		view.onEscape = onEscape
		view.onClose = onClose
	}

	static func dismantleNSView(_ view: EntryEventView, coordinator: ()) { view.detach() }
}

private final class EntryEventView: NSView {
	var onOutside: (@MainActor () -> Void)?
	var onEscape: (@MainActor () -> Void)?
	var onClose: (@MainActor () -> Void)?
	private var monitor: Any?
	private var closeObserver: NSObjectProtocol?

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		detach()
		guard let window else { return }
		monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
			let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
			return consumed ? nil : event
		}
		closeObserver = NotificationCenter.default.addObserver(
			forName: NSWindow.willCloseNotification, object: window, queue: .main
		) { [weak self] _ in
			MainActor.assumeIsolated { self?.onClose?() }
		}
	}

	func detach() {
		if let monitor { NSEvent.removeMonitor(monitor) }
		monitor = nil
		if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
		closeObserver = nil
	}

	/// `true`: Das Ereignis ist verbraucht. Popover und Menüs haben eigene Fenster.
	private func handle(_ event: NSEvent) -> Bool {
		guard let window, event.window === window, window.attachedSheet == nil else { return false }
		if event.type == .leftMouseDown {
			let point = convert(event.locationInWindow, from: nil)
			// `visibleRect` kann seit macOS 14 über die Ansicht hinausreichen.
			if !visibleRect.intersection(bounds).contains(point) { onOutside?() }
			return false
		}
		guard event.keyCode == 53, (window.firstResponder as? NSTextView)?.hasMarkedText() != true else {
			return false
		}
		onEscape?()
		return true
	}
}

// MARK: – Sichtbar halten

private struct RevealEditor: ViewModifier {
	@Environment(MacNavigation.self) private var nav
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let proxy: ScrollViewProxy

	func body(content: Content) -> some View {
		content.task(id: nav.editor?.slot) {
			guard let slot = nav.editor?.slot else { return }
			// Erst wenn die Kachel ihre Höhe hat.
			do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
			withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(slot) }
		}
	}
}

extension View {
	/// Klappt eine Kachel am Rand auf, rückt die Liste sie in die Sicht.
	func revealsEditor(_ proxy: ScrollViewProxy) -> some View { modifier(RevealEditor(proxy: proxy)) }
}
