import HorizontKit
import SwiftUI

struct ItemEditor<Value: View>: View {
	let title: String
	let saveTitle: String
	let saveIdentifier: String
	let saving: Bool
	let canSave: Bool
	let hasChanges: Bool
	let error: String?
	let save: () -> Void
	@ViewBuilder let fields: Value

	@Environment(\.dismiss) private var dismiss
	@State private var confirmDiscard = false

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(title)
				.font(DS.Typo.cardTitle)
				.accessibilityAddTraits(.isHeader)
				.padding(DS.Space.xl)

			ScrollView {
				VStack(alignment: .leading, spacing: DS.Space.lg) {
					fields.disabled(saving)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, DS.Space.xl)
				.padding(.bottom, DS.Space.lg)
			}
			// So hoch wie der Inhalt, erst darüber wird gescrollt.
			.frame(maxHeight: 420)
			.fixedSize(horizontal: false, vertical: true)

			Divider()
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				if let error { ErrorBanner(message: error) }
				HStack(spacing: DS.Space.sm) {
					Button("Abbrechen") {
						guard !saving else { return }
						if hasChanges { confirmDiscard = true } else { dismiss() }
					}
					.ghostButton()
					.keyboardShortcut(.cancelAction)
					.disabled(saving)

					Spacer(minLength: DS.Space.sm)

					Button(action: save) {
						Group {
							if saving {
								HStack(spacing: DS.Space.sm) {
									ProgressView().controlSize(.small)
									Text("Wird gespeichert …")
								}
							} else {
								Text(saveTitle)
							}
						}
						.padding(.horizontal, DS.Space.lg)
					}
					.primaryButton()
					.fixedSize()
					.keyboardShortcut(.defaultAction)
					.disabled(saving || !canSave)
					.accessibilityIdentifier(saveIdentifier)
				}
			}
			.padding(DS.Space.lg)
			.padding(.horizontal, DS.Space.sm)
		}
		.frame(width: 440)
		.background(DS.card)
		.interactiveDismissDisabled(saving || hasChanges)
		.alert("Entwurf verwerfen?", isPresented: $confirmDiscard) {
			Button("Weiter bearbeiten", role: .cancel) {}
			Button("Verwerfen", role: .destructive) { dismiss() }
		}
	}
}

struct ItemField<Value: View>: View {
	let title: String
	@ViewBuilder let content: Value

	var body: some View {
		LabeledContent(title) { content }
			.labeledContentStyle(ItemFieldStyle())
	}
}

struct ItemFieldStyle: LabeledContentStyle {
	private static let labelWidth: CGFloat = 92
	private static let spacing = DS.Space.md
	/// Einzug bis zur Inhaltsspalte, für Hinweise außerhalb eines Feldes.
	static let contentInset = labelWidth + spacing

	func makeBody(configuration: Configuration) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: Self.spacing) {
			configuration.label
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
				.frame(width: Self.labelWidth, alignment: .leading)
			configuration.content
				.labelsHidden()
				.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

struct ItemColorDot: View {
	let color: String?

	var body: some View {
		Circle()
			.fill(Color(hex: color))
			.frame(width: 8, height: 8)
			.accessibilityHidden(true)
	}
}

struct ItemCalendarLabel: View {
	let name: String
	let color: String
	var connection: String? = nil

	var body: some View {
		HStack(spacing: DS.Space.xs) {
			ItemColorDot(color: color)
			Text(connection.map { "\(name) · \($0)" } ?? name)
				.lineLimit(1)
		}
	}
}

struct ItemCategoryField: View {
	let categories: [TaskCategory]
	@Binding var category: String?

	var body: some View {
		if !categories.isEmpty || category != nil {
			ItemField(title: "Kategorie") {
				Picker("Kategorie", selection: $category) {
					Text("Ohne Kategorie").tag(Optional<String>.none)
					if let category, !categories.contains(where: { $0.name == category }) {
						Text(category).tag(Optional(category))
					}
					ForEach(categories, id: \.name) { category in
						HStack(spacing: DS.Space.xs) {
							ItemColorDot(color: category.color)
							Text(category.name)
						}
						.tag(Optional(category.name))
					}
				}
			}
		}
	}
}

/// Fälligkeit einer Aufgabe, abschaltbar.
struct ItemDueField: View {
	@Binding var hasDueDate: Bool
	@Binding var date: Date
	/// Bestehende Frist mit Uhrzeit. Sie lässt sich hier nur entfernen.
	var fixedTime: Date? = nil

	var body: some View {
		ItemField(title: "Fälligkeit") {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				Toggle("Fälligkeit", isOn: $hasDueDate)
					.toggleStyle(.switch)
					.controlSize(.small)
				if !hasDueDate {
					Text("Ohne Fälligkeit").foregroundStyle(DS.textSecondary)
				} else if let fixedTime {
					Text(fixedTime.formatted(date: .abbreviated, time: .shortened))
						.accessibilityLabel("Fällig am \(fixedTime.formatted(date: .long, time: .shortened))")
				} else {
					HStack(spacing: DS.Space.sm) {
						DatePicker("Fällig am", selection: $date, displayedComponents: .date)
							.labelsHidden()
						if Calendar.current.isDateInToday(date) {
							Text("Heute").font(DS.Typo.meta).foregroundStyle(DS.textSecondary)
						}
					}
				}
			}
		}
	}
}

struct ItemEventFields: View {
	@Binding var location: String
	@Binding var draft: EventDraft

	var body: some View {
		ItemField(title: "Ort") {
			TextField("Ort", text: $location, prompt: dsPrompt("Optional"))
				.dsField()
		}

		ItemField(title: "Ganztägig") {
			Toggle("Ganztägig", isOn: $draft.allDay)
				.toggleStyle(.switch)
				.controlSize(.small)
		}
		ItemField(title: "Beginn") {
			DatePicker("Beginn", selection: Binding(get: { draft.start }, set: { draft.setStart($0) }),
			           displayedComponents: components)
				.accessibilityIdentifier("event.start")
		}
		ItemField(title: "Ende") {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				DatePicker("Ende", selection: $draft.end, displayedComponents: components)
					.accessibilityIdentifier("event.end")
				if let message = draft.validationError {
					Text(message)
						.font(DS.Typo.meta)
						.foregroundStyle(DS.danger)
				}
			}
		}
	}

	private var components: DatePickerComponents { draft.allDay ? [.date] : [.date, .hourAndMinute] }
}
