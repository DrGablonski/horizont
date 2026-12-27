#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

public struct ItemColorDot: View {
	private let color: String?

	public init(color: String?) { self.color = color }

	/// Ohne `accessibilityHidden`: In der Auswahl eines Pickers verschwände
	/// sonst der ganze Picker für VoiceOver. Formen liest es ohnehin nicht vor.
	public var body: some View {
		Circle()
			.fill(Color(hex: color))
			.frame(width: 9, height: 9)
	}
}

public struct ItemCalendarLabel: View {
	private let name: String
	private let color: String
	private let connection: String?

	public init(name: String, color: String, connection: String? = nil) {
		self.name = name
		self.color = color
		self.connection = connection
	}

	public var body: some View {
		HStack(spacing: DS.Space.xs) {
			ItemColorDot(color: color)
			Text(connection.map { "\(name) · \($0)" } ?? name)
				.lineLimit(1)
		}
	}
}

public struct ItemTaskStatus: View {
	private let completed: Bool

	public init(completed: Bool) { self.completed = completed }

	public var body: some View {
		Image(systemName: completed ? "checkmark.circle.fill" : "circle")
			.font(.system(size: 20))
			.foregroundStyle(completed ? DS.success : DS.textSecondary)
			.accessibilityHidden(true)
	}
}

/// Haken mit großer Trefferfläche. Die Breite im Layout bleibt 24 Punkte.
public struct ItemTaskToggle: View {
	private let event: EventItem
	private let action: () async -> Void

	@State private var toggling = false

	public init(event: EventItem, action: @escaping () async -> Void) {
		self.event = event
		self.action = action
	}

	private var title: String { event.itemCompleted ? "Wieder öffnen" : "Abhaken" }

	public var body: some View {
		Button(action: toggle) {
			ItemTaskStatus(completed: event.itemCompleted)
				.frame(width: DS.touchTarget, height: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.hoverEffect(.highlight)
		.disabled(toggling)
		.accessibilityLabel("\(title): \(event.summary)")
		.accessibilityValue(event.itemCompleted ? "Erledigt" : "Offen")
		.padding(.horizontal, -10)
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

// MARK: – Formularfelder

/// Beschriftete Zeile eines Formulars.
public struct ItemField<Value: View>: View {
	private let title: String
	private let content: Value

	public init(title: String, @ViewBuilder content: () -> Value) {
		self.title = title
		self.content = content()
	}

	public var body: some View {
		LabeledContent(title) { content }
			.labeledContentStyle(ItemFieldStyle())
	}
}

public struct ItemFieldStyle: LabeledContentStyle {
	public init() {}

	public func makeBody(configuration: Configuration) -> some View {
		ViewThatFits(in: .horizontal) {
			HStack(spacing: DS.Space.md) {
				// Längere Beschriftungen wachsen, statt getrennt zu werden.
				label(configuration)
					.fixedSize(horizontal: true, vertical: false)
					.frame(minWidth: 92, alignment: .leading)
				configuration.content.labelsHidden().fixedSize()
				Spacer(minLength: 0)
			}
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				label(configuration)
				configuration.content.labelsHidden()
			}
		}
		.frame(maxWidth: .infinity, minHeight: DS.touchTarget, alignment: .leading)
	}

	private func label(_ configuration: Configuration) -> some View {
		configuration.label
			.font(.callout)
			.foregroundStyle(DS.textSecondary)
	}
}

public struct ItemCategoryField: View {
	private let categories: [TaskCategory]
	@Binding private var category: String?

	public init(categories: [TaskCategory], category: Binding<String?>) {
		self.categories = categories
		_category = category
	}

	public var body: some View {
		if !categories.isEmpty || category != nil {
			ItemField(title: "Kategorie") {
				Picker("Kategorie", selection: $category) {
					Text("Ohne Kategorie").tag(Optional<String>.none)
					if let category, !categories.contains(where: { $0.name == category }) {
						Text(category).tag(Optional(category))
					}
					ForEach(categories, id: \.name) { category in
						Text(category.name).tag(Optional(category.name))
					}
				}
				.tint(DS.accent)
			}
		}
	}
}

/// Fälligkeit einer Aufgabe, abschaltbar.
public struct ItemDueField: View {
	@Binding private var hasDueDate: Bool
	@Binding private var date: Date

	public init(hasDueDate: Binding<Bool>, date: Binding<Date>) {
		_hasDueDate = hasDueDate
		_date = date
	}

	public var body: some View {
		ItemField(title: "Fälligkeit") {
			Toggle("Fälligkeit", isOn: $hasDueDate)
				.tint(DS.accent)
		}
		if hasDueDate {
			ItemField(title: "Fällig am") {
				DatePicker("Fällig am", selection: $date, displayedComponents: .date)
					.environment(\.locale, Fmt.german)
					.tint(DS.accent)
			}
		}
	}
}

/// Ganztägig, Beginn und Ende eines Termins.
public struct ItemTimeFields: View {
	@Binding private var draft: EventDraft

	public init(draft: Binding<EventDraft>) { _draft = draft }

	public var body: some View {
		ItemField(title: "Ganztägig") {
			Toggle("Ganztägig", isOn: $draft.allDay)
				.tint(DS.accent)
		}
		ItemField(title: "Beginn") {
			DatePicker("Beginn", selection: Binding(get: { draft.start }, set: { draft.setStart($0) }),
			           displayedComponents: components)
				.environment(\.locale, Fmt.german)
				.tint(DS.accent)
				.accessibilityIdentifier("event.start")
		}
		ItemField(title: "Ende") {
			DatePicker("Ende", selection: $draft.end, displayedComponents: components)
				.environment(\.locale, Fmt.german)
				.tint(DS.accent)
				.accessibilityIdentifier("event.end")
		}
		if let message = draft.validationError {
			Text(message)
				.font(DS.Typo.meta)
				.foregroundStyle(DS.danger)
		}
	}

	private var components: DatePickerComponents { draft.allDay ? [.date] : [.date, .hourAndMinute] }
}

#endif
