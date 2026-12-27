#if canImport(UIKit) && os(iOS)
import HorizontKit
import Observation
import SwiftUI
import UIKit

/// Entwurf eines Eintrags, der in der Liste aufgeklappt ist.
@MainActor
@Observable
public final class EntryEditor {
	public let event: EventItem
	/// Stelle in der Liste: Mehrtägige Termine stehen mit derselben id an mehreren Tagen.
	public let slot: String
	public let originalDueDate: Date?

	public var summary: String
	public var category: String?
	public var hasDueDate: Bool
	public var dueDate: Date
	public var location: String
	public var draft: EventDraft
	public private(set) var saving = false
	public private(set) var error: String?

	/// Steht die Kachel gerade in einer Liste? Der Eintrag kann inzwischen fehlen.
	@ObservationIgnored var shown = false
	@ObservationIgnored private let initialDraft: EventDraft
	@ObservationIgnored private var pending: Task<Bool, Never>?

	public init(event: EventItem, slot: String) {
		let due = event.taskDueDate
		let eventDraft = EventDraft(startMs: event.startMs, endMs: event.endMs, allDay: event.allDay)
		self.event = event
		self.slot = slot
		originalDueDate = due
		initialDraft = eventDraft
		summary = event.summary
		category = event.category
		hasDueDate = due != nil
		dueDate = due ?? Calendar.current.startOfDay(for: .now)
		location = event.location ?? ""
		draft = eventDraft
	}

	public var isTask: Bool { event.kind == "task" }

	public var hasChanges: Bool {
		if summary != event.summary { return true }
		if isTask {
			return category != event.category || hasDueDate != (originalDueDate != nil)
				|| (hasDueDate && dueDate != originalDueDate)
		}
		return location != (event.location ?? "") || draft != initialDraft
	}

	/// `true`: Es gibt nichts (mehr) zu speichern. Ein laufendes Speichern oder
	/// Löschen wird abgewartet statt doppelt gesendet.
	public func save(_ store: any EntryStore) async -> Bool {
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
		return await run { await self.send(title, store) }
	}

	/// Nach der Rückfrage. `true`: Der Eintrag ist gelöscht.
	public func delete(_ store: any EntryStore) async -> Bool {
		if let pending { _ = await pending.value }
		return await run { await store.deleteEntry(self.event) }
	}

	private func run(_ action: @escaping @MainActor () async -> String?) async -> Bool {
		saving = true
		error = nil
		let task = Task { @MainActor in
			let failure = await action()
			saving = false
			error = failure
			pending = nil
			return failure == nil
		}
		pending = task
		return await task.value
	}

	private func send(_ title: String, _ store: any EntryStore) async -> String? {
		if isTask {
			// Das Update-API nimmt hier Datum oder Löschmarker an. Die bestehende
			// Uhrzeit bleibt erhalten, indem das Fristfeld beim Patch ausgelassen wird.
			let dueKey = hasDueDate && event.dueMs == nil
				? Fmt.dayKeyFormatter.string(from: dueDate) : event.dueKey
			return await store.updateTaskEdit(
				event, summary: title, category: category, dueKey: dueKey,
				clearDue: !hasDueDate && originalDueDate != nil,
				clearCategory: category == nil && event.category != nil)
		}
		let place = location.trimmingCharacters(in: .whitespacesAndNewlines)
		return await store.updateEventEdit(
			event, summary: title, allDay: draft.allDay, dayKey: draft.dayKey,
			startMs: draft.startMs, location: place.isEmpty ? nil : place,
			endMs: draft.endMs, endDateKey: draft.endDateKey)
	}
}

/// Welcher Eintrag aufgeklappt ist. Eine je Bereich anlegen und mit
/// `.entryEditing(_:)` an dessen Wurzel hängen.
///
/// Wer die Liste verlässt (umblättern, Bereich wechseln), ruft `leave()` auf.
@MainActor
@Observable
public final class EntryEditing {
	public private(set) var editor: EntryEditor?
	/// Speicherfehler eines Eintrags, dessen Kachel nicht mehr zu sehen ist.
	public var failure: String?
	@ObservationIgnored public let store: any EntryStore

	public init(store: any EntryStore) {
		self.store = store
	}

	public static func slot(_ dayKey: String, _ event: EventItem) -> String { "\(dayKey).\(event.id)" }

	/// Klappt den Eintrag auf, sobald der bisherige gespeichert ist.
	public func open(_ event: EventItem, slot: String, animated: Bool = true) async {
		guard editor?.slot != slot else { return }
		if await !finish(), let editor {
			guard !editor.shown else { return }
			// Die alte Kachel ist nicht zu sehen und darf andere Einträge nicht blockieren.
			report(editor)
		}
		if animated {
			animate { editor = EntryEditor(event: event, slot: slot) }
		} else {
			editor = EntryEditor(event: event, slot: slot)
		}
	}

	/// Speichert und klappt zu. Bei einem Fehler bleibt die Kachel offen.
	@discardableResult
	public func finish() async -> Bool {
		guard let current = editor else { return true }
		guard await current.save(store) else { return false }
		if editor === current { cancel() }
		return true
	}

	/// Wie `finish`, meldet Fehler aber auch außerhalb der Kachel.
	public func leave() async {
		guard let current = editor else { return }
		if await !finish(), !current.shown { report(current) }
	}

	/// Wie `leave`, erbittet aber Zeit, damit iOS die App nicht mitten im
	/// Speichern anhält.
	func leaveInBackground() {
		guard editor != nil else { return }
		let application = UIApplication.shared
		var token = UIBackgroundTaskIdentifier.invalid
		let end = {
			guard token != .invalid else { return }
			application.endBackgroundTask(token)
			token = .invalid
		}
		token = application.beginBackgroundTask(withName: "Eintrag speichern") {
			MainActor.assumeIsolated { end() }
		}
		Task {
			await leave()
			end()
		}
	}

	/// Verwirft den Entwurf.
	public func cancel() {
		animate { editor = nil }
	}

	private func report(_ editor: EntryEditor) {
		guard let error = editor.error else { return }
		failure = "„\(editor.event.summary)“ wurde nicht gespeichert. \(error)"
	}

	private func animate(_ change: () -> Void) {
		withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .snappy(duration: 0.2), change)
	}
}

private struct EntryEditingHost: ViewModifier {
	@Environment(\.scenePhase) private var scenePhase
	@Bindable var editing: EntryEditing

	func body(content: Content) -> some View {
		content
			.environment(editing)
			.onChange(of: scenePhase) { _, phase in
				if phase == .background { editing.leaveInBackground() }
			}
			.onDisappear { Task { await editing.leave() } }
			.alert("Nicht gespeichert", isPresented: Binding(
				get: { editing.failure != nil },
				set: { if !$0 { editing.failure = nil } }
			)) {
				Button("OK", role: .cancel) {}
			} message: {
				Text(editing.failure ?? "")
			}
	}
}

private struct RevealEditor: ViewModifier {
	@Environment(EntryEditing.self) private var editing
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	let proxy: ScrollViewProxy

	func body(content: Content) -> some View {
		content.task(id: editing.editor?.slot) {
			guard let slot = editing.editor?.slot else { return }
			// Erst wenn die Kachel ihre Höhe hat.
			do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
			// Ziel ist die Kachel selbst: Die ID der Zeile findet `scrollTo` mit
			// den Maßen von vor dem Aufklappen und bewegt dann nichts.
			withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
				proxy.scrollTo(EntryTile.scrollID(slot))
			}
		}
	}
}

extension View {
	/// Stellt `EntryRow` und `EntryTile` darunter den Bearbeitungsstand bereit,
	/// speichert beim Verlassen und meldet liegengebliebene Fehler.
	public func entryEditing(_ editing: EntryEditing) -> some View {
		modifier(EntryEditingHost(editing: editing))
	}

	/// Klappt eine Kachel am Rand auf, rückt die Liste sie in die Sicht.
	public func revealsEditor(_ proxy: ScrollViewProxy) -> some View {
		modifier(RevealEditor(proxy: proxy))
	}
}
#endif
