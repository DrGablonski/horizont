#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit
import UserNotifications

/// Einstellungsseite „Mitteilungen“ – dieselbe Auswahl wie am Mac. Jede Änderung
/// wird gespeichert und sofort neu geplant.
struct NotificationSettings: View {
	@Environment(SettingsContext.self) private var context
	@Environment(\.openURL) private var openURL
	@Environment(\.scenePhase) private var scenePhase
	@State private var settings = ReminderSettings.load()
	@State private var status: UNAuthorizationStatus?
	@State private var planned: (count: Int, next: Date?) = (0, nil)
	@State private var sending = false
	@State private var result: (ok: Bool, text: String)?

	private var reminders: LocalReminders { .shared }
	private var store: any DialogSettingsStore { context.store }

	var body: some View {
		DialogSettingsSection("Mitteilungen auf diesem Gerät") {
			row("Mitteilungen", hint: "Werden im Voraus geplant, Horizont muss dafür nicht geöffnet sein.",
			    identifier: "notify.master", isOn: master)
			permission
			if settings.master {
				choices
				Divider()
				more
			}
		}
		.task { await load() }
		.onChange(of: scenePhase) { _, phase in
			// Die Erlaubnis kann sich in den Systemeinstellungen geändert haben.
			if phase == .active { Task { await apply(settings) } }
		}
		.onChange(of: settings) { _, new in
			result = nil
			Task { await apply(new) }
		}
	}

	// MARK: – Schalter

	private var master: Binding<Bool> {
		Binding(
			get: { settings.master },
			set: { on in
				guard on else { return settings.master = false }
				Task {
					// Ohne Erlaubnis bleibt der Schalter aus, der Hinweis erklärt es.
					let granted = await reminders.requestAuthorization()
					status = await reminders.authorizationStatus()
					if granted { settings.master = true }
				}
			})
	}

	@ViewBuilder private var choices: some View {
		Divider()
		row("Vor Terminen erinnern", hint: "Gilt für Termine mit Uhrzeit, nicht für ganztägige.",
		    identifier: "notify.events", isOn: $settings.eventsOn)
		if settings.eventsOn {
			LabeledContent("Zeitpunkt") {
				Picker("Zeitpunkt", selection: $settings.eventLead) {
					ForEach(ReminderSettings.leadOptions, id: \.self) { Text(Self.leadLabel($0)).tag($0) }
				}
				.labelsHidden()
			}
			.frame(minHeight: DS.touchTarget)
		}
		row("Tagesplan", hint: "Einmal am Tag alle Termine und offenen Aufgaben.",
		    identifier: "notify.dayPlan", isOn: $settings.dayPlanOn)
		if settings.dayPlanOn {
			time("Uhrzeit für den Tagesplan", $settings.dayPlanTime)
		}
		row("Überfällige Aufgaben", hint: "Einmal am Tag alle Aufgaben, deren Frist vorbei ist.",
		    identifier: "notify.overdue", isOn: $settings.overdueOn)
		if settings.overdueOn {
			time("Uhrzeit für Überfälliges", $settings.overdueTime)
		}
	}

	private func row(_ title: String, hint: String, identifier: String, isOn: Binding<Bool>) -> some View {
		Toggle(isOn: isOn) {
			VStack(alignment: .leading, spacing: 2) {
				Text(title).font(DS.Typo.entry)
				Text(hint)
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
		}
		.frame(minHeight: DS.touchTarget)
		.accessibilityIdentifier(identifier)
	}

	private func time(_ label: String, _ value: Binding<String>) -> some View {
		DatePicker("Uhrzeit", selection: value.timeOfDay, displayedComponents: .hourAndMinute)
			.environment(\.locale, Fmt.german)
			.frame(minHeight: DS.touchTarget)
			.accessibilityLabel(label)
	}

	// MARK: – Ton, Filter, Testen

	@ViewBuilder private var more: some View {
		Toggle("Ton abspielen", isOn: $settings.sound)
			.frame(minHeight: DS.touchTarget)
			.accessibilityIdentifier("notify.sound")

		filter("Nur diese Kalender", hint: "Ohne Auswahl gelten alle Kalender.",
		       options: calendarOptions, selection: $settings.calendars,
		       loading: !store.calendarsLoaded && store.calendarsError == nil,
		       error: store.calendarsError, retry: { Task { await store.loadCalendars() } })
		filter("Nur diese Kategorien", hint: "Gilt für Aufgaben. Ohne Auswahl gelten alle Kategorien.",
		       options: categoryOptions, selection: $settings.categories)

		// Bei großer Schrift untereinander.
		ViewThatFits(in: .horizontal) {
			HStack(spacing: DS.Space.sm) {
				testMenu
				Spacer(minLength: DS.Space.sm)
				resetButton
			}
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				testMenu
				resetButton
			}
		}
		if let result {
			if result.ok {
				SuccessFlash(text: result.text)
			} else {
				ErrorBanner(message: result.text)
			}
		}

		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(overviewText)
				.accessibilityIdentifier("notify.overview")
			Text("""
				iOS lässt Apps nicht dauerhaft laufen. Deshalb plant Horizont im Voraus: höchstens \
				\(ReminderPlan.limit) Mitteilungen, Tagesplan und Überfälliges für die nächsten \
				\(ReminderPlan.digestDays) Tage. Neu geplant wird beim Öffnen, bei Änderungen und gelegentlich \
				im Hintergrund. Was du auf anderen Geräten änderst, kommt erst dann an.
				""")
			if UIApplication.shared.backgroundRefreshStatus != .available {
				Text("Die Hintergrundaktualisierung ist ausgeschaltet. Horizont plant dann nur neu, wenn du die App öffnest.")
					.foregroundStyle(DS.warning)
			}
		}
		.font(DS.Typo.meta)
		.foregroundStyle(DS.textSecondary)
	}

	private var testMenu: some View {
		Menu {
			Button("Testmitteilung") { send(.test) }
			Button("Nächster Termin") { send(.event) }
			Button("Tagesplan") { send(.dayPlan) }
			Button("Überfällige Aufgaben") { send(.overdue) }
		} label: {
			Label("Testen", systemImage: "bell.badge")
				.frame(minHeight: DS.touchTarget)
		}
		.disabled(sending)
		.accessibilityIdentifier("notify.test")
	}

	private var resetButton: some View {
		Button("Erinnerungen zurücksetzen") { reset() }
			.ghostButton()
			.frame(minHeight: DS.touchTarget)
			.accessibilityIdentifier("notify.reset")
	}

	private var calendarOptions: [Option] {
		// Ausgeblendete Kalender melden nie; gezeigt nur, solange sie gewählt sind.
		store.calendars.filter { !$0.hidden || settings.calendars.contains($0.id) }.map { calendar in
			let source = store.connections.first { $0.id == calendar.connectionId }?.name
				?? calendar.connectionName
			var name = source.map { "\(calendar.name) · \($0)" } ?? calendar.name
			if calendar.hidden { name += " (ausgeblendet)" }
			return Option(id: calendar.id, name: name,
			              color: Color(hex: calendar.colorOverride ?? calendar.color))
		}
	}

	private var categoryOptions: [Option] {
		store.categories.map { Option(id: $0.name, name: $0.name, color: Color(hex: $0.color)) }
	}

	private struct Option: Identifiable {
		let id: String
		let name: String
		let color: Color
	}

	private func filter(_ title: String, hint: String, options: [Option], selection: Binding<[String]>,
	                    loading: Bool = false, error: String? = nil,
	                    retry: (() -> Void)? = nil) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(title)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
				.accessibilityAddTraits(.isHeader)
			if let error {
				ErrorBanner(message: error, retry: retry)
			}
			if loading {
				ProgressView()
			} else if options.isEmpty {
				Text("Keine Einträge vorhanden.")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textTertiary)
			} else {
				SettingsFlowLayout(horizontalSpacing: DS.Space.sm, verticalSpacing: DS.Space.xs) {
					ForEach(options) { option in
						let on = selection.wrappedValue.contains(option.id)
						Button {
							if on {
								selection.wrappedValue.removeAll { $0 == option.id }
							} else {
								selection.wrappedValue.append(option.id)
							}
						} label: {
							Label {
								Text(option.name)
							} icon: {
								Image(systemName: on ? "checkmark.circle.fill" : "circle")
									.foregroundStyle(option.color)
							}
							.frame(minHeight: DS.touchTarget)
						}
						.ghostButton()
						.accessibilityAddTraits(on ? .isSelected : [])
					}
				}
			}
			if !selection.wrappedValue.isEmpty {
				// Etwa nach einem Kontowechsel: Sonst käme unbemerkt nichts mehr.
				if !loading, !options.contains(where: { selection.wrappedValue.contains($0.id) }) {
					Text("Die bisherige Auswahl gibt es nicht mehr.")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.warning)
				}
				Button("Auswahl aufheben") { selection.wrappedValue = [] }
					.frame(minHeight: DS.touchTarget)
			}
			Text(hint)
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
	}

	// MARK: – Erlaubnis

	@ViewBuilder private var permission: some View {
		if status == .denied {
			Label("iOS blockiert Mitteilungen von Horizont.", systemImage: "exclamationmark.triangle")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.warning)
			Button("Systemeinstellungen öffnen") {
				if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
			}
			.ghostButton()
		} else if status == .notDetermined, settings.master {
			Label("iOS braucht noch deine Erlaubnis.", systemImage: "exclamationmark.triangle")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.warning)
			Button("Mitteilungen erlauben") {
				Task {
					_ = await reminders.requestAuthorization()
					await apply(settings)
				}
			}
			.ghostButton()
		}
	}

	// MARK: – Aktionen

	private func load() async {
		if !store.calendarsLoaded { await store.loadCalendars() }
		await store.loadConnections()
		await store.loadCategories()
		if let home = store.home { await reminders.sync(home) }
		await refresh()
	}

	private func apply(_ new: ReminderSettings) async {
		await reminders.update(new)
		await refresh()
	}

	private func refresh() async {
		status = await reminders.authorizationStatus()
		planned = await reminders.overview()
	}

	private func reset() {
		Task {
			await reminders.resetLog()
			await refresh()
			result = (true, "Zurückgesetzt. Horizont darf noch einmal an dieselben Termine erinnern.")
		}
	}

	/// Schickt die gewählte Vorlage sofort, mit frischen Daten.
	private func send(_ kind: ReminderPlan.Preview) {
		guard !sending else { return }
		sending = true
		result = nil
		Task {
			defer { sending = false }
			if kind != .test {
				await store.loadHome()
				guard store.home != nil else {
					result = (false, "Keine Daten vom Server – Server und Login prüfen.")
					return
				}
			}
			do {
				result = try await reminders.sendPreview(kind, home: store.home)
					? (true, "Mitteilung gesendet.")
					: (false, "iOS erlaubt Horizont keine Mitteilungen.")
			} catch {
				result = (false, error.localizedDescription)
			}
			await refresh()
		}
	}

	private var overviewText: String {
		guard let next = planned.next else { return "Gerade ist nichts geplant." }
		let count = planned.count == 1 ? "1 Mitteilung" : "\(planned.count) Mitteilungen"
		let time = Fmt.time(Int(next.timeIntervalSince1970 * 1000))
		return "Geplant: \(count). Nächste: \(Fmt.relativeDay(next)), \(time) Uhr."
	}

	private static func leadLabel(_ minutes: Int) -> String {
		switch minutes {
		case 0: "Genau zum Beginn"
		case 1: "1 Minute vorher"
		case 60: "1 Stunde vorher"
		case 120: "2 Stunden vorher"
		case 1440: "1 Tag vorher"
		default: "\(minutes) Minuten vorher"
		}
	}
}
#endif
