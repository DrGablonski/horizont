#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit

// MARK: – Kalenderquellen

/// Wie auf dem Mac: je Verbindung ein Abschnitt mit ihren Kalendern. Alles
/// Seltene steckt im Menü der Verbindung bzw. des Kalenders.
struct ConnectionsPage: View {
	@Environment(SettingsContext.self) private var context
	private var store: any DialogSettingsStore { context.store }

	private enum Sheet: Identifiable {
		case add
		case edit(ConnectionView)
		case newCalendar(connectionId: String)
		case rename(CalendarView)
		case delete(CalendarView)

		var id: String {
			switch self {
			case .add: "add"
			case .edit(let connection): "edit-\(connection.id)"
			case .newCalendar(let id): "new-\(id)"
			case .rename(let calendar): "rename-\(calendar.id)"
			case .delete(let calendar): "delete-\(calendar.id)"
			}
		}
	}

	@State private var sheet: Sheet?
	@State private var deleteTarget: ConnectionView?
	@State private var primaryTarget: ConnectionView?

	@State private var testing: Set<String> = []
	@State private var results: [String: TestResult] = [:]
	@State private var errors: [String: String] = [:]

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.xxl) {
				VStack(alignment: .leading, spacing: DS.Space.xs) {
					Text("Horizont holt deine Kalender über CalDAV. Das ist ein Standard, mit dem Dienste wie iCloud oder Nextcloud Kalender austauschen.")
					Text("Neue Einträge landen im Kalender mit dem Stern, ohne Stern im ersten passenden Kalender der Hauptverbindung.")
				}
				.foregroundStyle(DS.textSecondary)
				if let error = store.calendarsError {
					ErrorBanner(message: error, retry: { Task { await reload() } })
				}
				ForEach(store.connections) { connection in
					connectionSection(connection)
				}
				let other = store.calendars.filter { calendar in
					!store.connections.contains { $0.id == calendar.connectionId }
				}
				if !other.isEmpty {
					DialogSettingsSection("Weitere Kalender") {
						ForEach(other) { calendar in row(calendar) }
					}
				}
				Button {
					sheet = .add
				} label: {
					Label("Kalenderquelle hinzufügen", systemImage: "plus")
						.frame(minHeight: 32)
				}
				.ghostButton()
			}
			.settingsContent()
		}
		.refreshable { await reload() }
		.task { await reload() }
		.sheet(item: $sheet) { sheet in
			switch sheet {
			case .add: ConnectionEditSheet()
			case .edit(let connection): ConnectionEditSheet(connection: connection)
			case .newCalendar(let id): CreateCalendarSheet(connectionId: id)
			case .rename(let calendar): RenameCalendarSheet(calendar: calendar)
			case .delete(let calendar): DeleteCalendarSheet(calendar: calendar)
			}
		}
		.alert("Zur Hauptverbindung machen?", isPresented: presented($primaryTarget), presenting: primaryTarget) { connection in
			Button("Abbrechen", role: .cancel) {}
			Button("Zur Hauptverbindung machen") { setPrimary(connection) }
		} message: { connection in
			Text("Workflows und neue Einträge ohne Standardkalender verwenden dann „\(connection.name)“. Die Workflows der bisherigen Hauptverbindung werden ausgeblendet und sind nach einem erneuten Rollenwechsel wieder sichtbar.")
		}
		.alert("Verbindung löschen?", isPresented: presented($deleteTarget), presenting: deleteTarget) { connection in
			Button("Abbrechen", role: .cancel) {}
			Button("Löschen", role: .destructive) { delete(connection) }
		} message: { connection in
			Text("„\(connection.name)“ wird aus Horizont entfernt. Deine Kalender bleiben beim Anbieter erhalten.")
		}
	}

	private func presented<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
		Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
	}

	private func connectionSection(_ connection: ConnectionView) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			HStack(alignment: .top, spacing: DS.Space.sm) {
				VStack(alignment: .leading, spacing: DS.Space.xxs) {
					Text(connection.name)
						.font(DS.Typo.cardTitle)
						.accessibilityAddTraits(.isHeader)
					Text("\(connection.username) · \(connection.url)")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
						.lineLimit(1)
						.truncationMode(.middle)
					if connection.role == "primary" && store.connections.count > 1 {
						Chip(text: "Hauptverbindung", color: DS.accent)
					}
					if !connection.hasPassword {
						Chip(text: "Kein Passwort gesetzt", color: DS.warning,
						     systemImage: "exclamationmark.triangle.fill")
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				connectionMenu(connection)
			}
			if testing.contains(connection.id) {
				ProgressView("Wird getestet …")
			}
			if let result = results[connection.id] {
				Chip(text: "Verbunden, \(result.calendars?.count ?? 0) Kalender",
				     color: DS.success, systemImage: "checkmark.circle.fill")
			}
			if let error = errors[connection.id] {
				ErrorBanner(message: error)
			}
			let calendars = store.calendars.filter { $0.connectionId == connection.id }
			ForEach(calendars) { calendar in row(calendar) }
			if calendars.isEmpty {
				Divider()
				Text(store.calendarsLoaded ? "Keine Kalender in dieser Quelle." : "Kalender werden geladen …")
					.foregroundStyle(DS.textSecondary)
			}
		}
	}

	private func connectionMenu(_ connection: ConnectionView) -> some View {
		Menu {
			Button("Verbindung testen", systemImage: "bolt") { test(connection) }
				.disabled(testing.contains(connection.id))
			Button("Bearbeiten …", systemImage: "pencil") { sheet = .edit(connection) }
			if connection.role != "primary" {
				Button("Zur Hauptverbindung machen", systemImage: "star.circle") { primaryTarget = connection }
			}
			Button("Neuer Kalender …", systemImage: "calendar.badge.plus") {
				sheet = .newCalendar(connectionId: connection.id)
			}
			Divider()
			Button("Löschen …", systemImage: "trash", role: .destructive) { deleteTarget = connection }
		} label: {
			Image(systemName: "ellipsis.circle")
				.frame(width: DS.touchTarget, height: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.accessibilityLabel("Verbindung \(connection.name) verwalten")
	}

	private func row(_ calendar: CalendarView) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Divider()
			SourceCalendarRow(calendar: calendar,
			                  rename: { sheet = .rename(calendar) },
			                  delete: { sheet = .delete(calendar) })
		}
	}

	// MARK: Aktionen

	private func reload() async {
		await store.loadConnections()
		await store.loadCalendars()
	}

	private func test(_ connection: ConnectionView) {
		guard !testing.contains(connection.id) else { return }
		testing.insert(connection.id)
		errors[connection.id] = nil
		results[connection.id] = nil
		Task {
			let result = await store.testConnection(id: connection.id)
			testing.remove(connection.id)
			if let result, result.ok {
				results[connection.id] = result
				await store.loadCalendars()
			} else {
				errors[connection.id] = result?.error ?? "Verbindung fehlgeschlagen."
			}
		}
	}

	private func setPrimary(_ connection: ConnectionView) {
		errors[connection.id] = nil
		Task { errors[connection.id] = await store.setPrimaryConnection(connection.id) }
	}

	private func delete(_ connection: ConnectionView) {
		errors[connection.id] = nil
		Task {
			do {
				_ = try await context.client.deleteConnection(id: connection.id)
				await reload()
			} catch {
				errors[connection.id] = error.localizedDescription
			}
		}
	}
}

/// Anlegen und Bearbeiten einer Kalenderquelle samt Test der Formularwerte.
private struct ConnectionEditSheet: View {
	/// nil = neue Verbindung.
	var connection: ConnectionView? = nil

	@Environment(SettingsContext.self) private var context
	private var store: any DialogSettingsStore { context.store }
	@Environment(\.dismiss) private var dismiss

	@State private var providerId = ""
	@State private var name = ""
	@State private var url = ""
	@State private var username = ""
	@State private var password = ""
	@State private var makePrimary = false
	@State private var error: String?
	@State private var testing = false
	@State private var testResult: TestResult?
	@State private var saving = false

	private var isEdit: Bool { connection != nil }

	private var selectedPreset: ProviderPreset? {
		store.providerPresets.first { $0.id == providerId }
	}

	private var complete: Bool {
		!url.settingsTrimmed.isEmpty && !username.settingsTrimmed.isEmpty && (isEdit || !password.isEmpty)
	}

	private var hasChanges: Bool {
		guard let connection else { return !(name + url + username + password).isEmpty }
		return name != connection.name || url != connection.url
			|| username != connection.username || !password.isEmpty
	}

	var body: some View {
		DialogEditor(title: isEdit ? "Verbindung bearbeiten" : "Kalenderquelle hinzufügen",
		             saveTitle: isEdit ? "Speichern" : "Hinzufügen", saveIdentifier: "connection.save",
		             saving: saving, canSave: complete && !name.settingsTrimmed.isEmpty,
		             hasChanges: hasChanges, error: error, save: save) {
			DialogField("Anbieter") {
				Picker("Anbieter", selection: $providerId) {
					Text("Eigene …").tag("")
					ForEach(store.providerPresets, id: \.id) { preset in
						Text(preset.label).tag(preset.id)
					}
				}
			}
			if let hint = selectedPreset?.hint {
				note(hint)
			}
			DialogField("Name") {
				TextField("Name", text: $name, prompt: dsPrompt("z. B. iCloud"))
					.accessibilityLabel("Name")
					.dsField()
			}
			DialogField("Adresse") {
				TextField("Adresse", text: $url, prompt: dsPrompt("https://…"))
					.accessibilityLabel("Adresse")
					.keyboardType(.URL)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
					.dsField()
			}
			DialogField(selectedPreset?.usernameLabel ?? "Benutzername") {
				TextField("Benutzername", text: $username, prompt: dsPrompt("E-Mail"))
					.accessibilityLabel("Benutzername")
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
					.dsField()
			}
			DialogField("Passwort") {
				SecureField("Passwort", text: $password,
				            prompt: dsPrompt(isEdit ? "Leer lassen, um es zu behalten" : "App-spezifisches Passwort"))
					.accessibilityLabel("Passwort")
					.dsField()
			}
			if !isEdit {
				if store.connections.isEmpty {
					note("Die erste Verbindung wird automatisch Hauptverbindung.")
				} else {
					Toggle("Als Hauptverbindung verwenden", isOn: $makePrimary)
					note("Workflows und neue Einträge ohne Standardkalender kommen dann aus dieser Verbindung. Die bisherige Hauptverbindung wird Zusatzverbindung.")
				}
			}
			Button(testing ? "Wird getestet …" : "Erst testen", action: test)
				.ghostButton()
				.disabled(testing || !complete)
			if let testResult {
				if testResult.ok {
					SuccessFlash(text: "Verbindung funktioniert. Gefundene Kalender: \(testResult.calendars?.count ?? 0)")
				} else {
					ErrorBanner(message: testResult.error ?? "Verbindungstest fehlgeschlagen.")
				}
			}
		}
		.task {
			if store.providerPresets.isEmpty { await store.loadProviderPresets() }
		}
		.onAppear {
			guard let connection, name.isEmpty else { return }
			providerId = connection.provider
			name = connection.name
			url = connection.url
			username = connection.username
		}
		.onChange(of: providerId) { _, id in
			// Nur neue Verbindungen vorausfüllen; Bestandsdaten nicht überschreiben.
			guard !isEdit, let preset = store.providerPresets.first(where: { $0.id == id }) else { return }
			url = preset.url
			if name.isEmpty { name = preset.label }
		}
	}

	private func note(_ text: String) -> some View {
		Text(text)
			.font(DS.Typo.meta)
			.foregroundStyle(DS.textSecondary)
	}

	/// Testet die Formularwerte, ohne zu speichern.
	private func test() {
		guard !testing else { return }
		testing = true
		error = nil
		testResult = nil
		let address = url.settingsTrimmed
		let user = username.settingsTrimmed
		Task {
			do {
				testResult = try await context.client.testConnection(url: address, username: user, password: password)
			} catch {
				self.error = error.localizedDescription
			}
			testing = false
		}
	}

	private func save() {
		guard complete, !saving else { return }
		saving = true
		error = nil
		let title = name.settingsTrimmed
		let address = url.settingsTrimmed
		let user = username.settingsTrimmed
		let provider = providerId.isEmpty ? nil : providerId
		Task {
			do {
				if let connection {
					_ = try await context.client.updateConnection(
						id: connection.id, name: title, url: address, username: user,
						password: password, provider: provider)
				} else {
					_ = try await context.client.createConnection(
						name: title, url: address, username: user, password: password,
						provider: provider, role: makePrimary ? "primary" : nil)
				}
				await store.loadConnections()
				await store.loadCalendars()
				dismiss()
			} catch {
				saving = false
				self.error = error.localizedDescription
			}
		}
	}
}

// MARK: – Kalender

/// Farbe, Name, Standard-Stern und Menü; darunter die beiden Schalter.
private struct SourceCalendarRow: View {
	let calendar: CalendarView
	let rename: () -> Void
	let delete: () -> Void

	@Environment(SettingsContext.self) private var context
	@State private var color: Color?
	@State private var error: String?
	@State private var working = false

	private var store: any DialogSettingsStore { context.store }

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			HStack(spacing: DS.Space.sm) {
				ColorPicker("Farbe von \(calendar.name)", selection: Binding(
					get: { color ?? Color(hex: calendar.color) }, set: { color = $0 }
				), supportsOpacity: false)
				.labelsHidden()
				Text(calendar.name)
					.font(DS.Typo.rowTitle)
					.foregroundStyle(calendar.hidden ? DS.textSecondary : DS.textPrimary)
					.frame(maxWidth: .infinity, alignment: .leading)
				starButton
				Menu {
					Button("Umbenennen …", systemImage: "pencil", action: rename)
					Button("Löschen …", systemImage: "trash", role: .destructive, action: delete)
				} label: {
					Image(systemName: "ellipsis.circle")
						.frame(width: DS.touchTarget, height: DS.touchTarget)
						.contentShape(Rectangle())
				}
				.accessibilityLabel("Kalender \(calendar.name) verwalten")
			}
			if !calendar.writable && !calendar.writeDisabled {
				Chip(text: "Server: schreibgeschützt", systemImage: "lock.fill")
			}
			ViewThatFits(in: .horizontal) {
				HStack(spacing: DS.Space.xl) { switches }
				VStack(alignment: .leading, spacing: 0) { switches }
			}
			.font(DS.Typo.meta)
			if let error { ErrorBanner(message: error) }
		}
		.disabled(working)
		// Der Farbwähler meldet beim Ziehen laufend; erst die Ruhe danach speichern.
		.task(id: color.map(hexString)) {
			guard let color else { return }
			let hex = hexString(from: color)
			guard hex.caseInsensitiveCompare(calendar.color) != .orderedSame else { return }
			try? await Task.sleep(for: .milliseconds(700))
			guard !Task.isCancelled else { return }
			Task { error = await store.updateCalendarEdit(calendar.id, patch: ["color": hex]) }
		}
	}

	private var starButton: some View {
		Button {
			update {
				if calendar.isDefault { await store.clearDefaultCalendar(calendar.id) }
				else { await store.setDefaultCalendar(calendar.id) }
				return store.calendarsError
			}
		} label: {
			Image(systemName: calendar.isDefault ? "star.fill" : "star")
				.foregroundStyle(calendar.isDefault ? DS.accent : DS.textSecondary)
				.frame(width: DS.touchTarget, height: DS.touchTarget)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		// Entfernen geht immer, Festlegen nur bei sichtbar und beschreibbar.
		.disabled(!calendar.isDefault && (!calendar.writable || calendar.hidden))
		.accessibilityLabel(calendar.isDefault ? "Standardkalender entfernen" : "Als Standardkalender festlegen")
	}

	@ViewBuilder private var switches: some View {
		Toggle("Sichtbar", isOn: Binding(get: { !calendar.hidden }, set: { visible in
			update {
				// Der Server überspringt ausgeblendete Standardkalender.
				if !visible && calendar.isDefault { await store.clearDefaultCalendar(calendar.id) }
				await store.toggleCalendarVisibility(calendar.id)
				return store.calendarsError
			}
		}))
		.fixedSize()
		.frame(minHeight: DS.touchTarget)
		Toggle("Beschreibbar", isOn: Binding(get: { calendar.writable && !calendar.writeDisabled }, set: { writable in
			update {
				if !writable && calendar.isDefault { await store.clearDefaultCalendar(calendar.id) }
				return await store.updateCalendarEdit(calendar.id, patch: ["writeDisabled": !writable])
			}
		}))
		.fixedSize()
		.frame(minHeight: DS.touchTarget)
		// Bei Server-Schreibschutz bringt der lokale Schalter nichts.
		.disabled(!calendar.writable && !calendar.writeDisabled)
	}

	private func update(_ action: @escaping () async -> String?) {
		guard !working else { return }
		working = true
		Task {
			error = await action()
			working = false
		}
	}
}

/// Umbenennen (PATCH name; nicht jeder Anbieter erlaubt das).
private struct RenameCalendarSheet: View {
	let calendar: CalendarView

	@Environment(SettingsContext.self) private var context
	@Environment(\.dismiss) private var dismiss

	@State private var name: String
	@State private var error: String?
	@State private var saving = false

	init(calendar: CalendarView) {
		self.calendar = calendar
		_name = State(initialValue: calendar.name)
	}

	var body: some View {
		DialogEditor(title: "Kalender umbenennen", saveTitle: "Kalender speichern",
		             saveIdentifier: "calendar.rename", saving: saving,
		             canSave: !name.settingsTrimmed.isEmpty, hasChanges: name != calendar.name,
		             error: error, save: save) {
			DialogField("Name") {
				TextField("Name", text: $name)
					.accessibilityLabel("Name")
					.autocorrectionDisabled()
					.dsField()
			}
			Text("Lässt der Anbieter das Umbenennen nicht zu, gilt der neue Name nur in Horizont.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
		.presentationDetents([.medium, .large])
	}

	private func save() {
		guard !name.settingsTrimmed.isEmpty, !saving else { return }
		saving = true
		error = nil
		Task {
			error = await context.store.updateCalendarEdit(calendar.id, patch: ["name": name.settingsTrimmed])
			saving = false
			if error == nil { dismiss() }
		}
	}
}

/// Löschen beim Anbieter, sicherheitshalber nur bei exakt getipptem Namen.
private struct DeleteCalendarSheet: View {
	let calendar: CalendarView

	@Environment(SettingsContext.self) private var context
	@Environment(\.dismiss) private var dismiss

	@State private var typed = ""
	@State private var error: String?
	@State private var deleting = false

	private var matches: Bool { typed.settingsTrimmed == calendar.name }

	var body: some View {
		DialogEditor(title: "Kalender löschen?", saveTitle: "Endgültig löschen",
		             saveIdentifier: "calendar.delete", saving: deleting, canSave: matches,
		             hasChanges: false, error: error, save: delete) {
			Text("„\(calendar.name)“ wird auch beim Anbieter gelöscht. Alle Termine und Aufgaben darin gehen endgültig verloren.")
				.foregroundStyle(DS.textSecondary)
			DialogField("Tippe zur Bestätigung den Namen des Kalenders ein.") {
				TextField("Name bestätigen", text: $typed)
					.accessibilityLabel("Name bestätigen")
					.autocorrectionDisabled()
					.textInputAutocapitalization(.never)
					.dsField()
			}
		}
		.presentationDetents([.medium, .large])
	}

	private func delete() {
		guard matches, !deleting else { return }
		deleting = true
		error = nil
		Task {
			error = await context.store.deleteCalendar(calendar.id, name: typed.settingsTrimmed)
			deleting = false
			if error == nil { dismiss() }
		}
	}
}

/// Neuen Kalender in einer Verbindung anlegen.
private struct CreateCalendarSheet: View {
	let connectionId: String

	@Environment(SettingsContext.self) private var context
	private var store: any DialogSettingsStore { context.store }
	@Environment(\.dismiss) private var dismiss

	@State private var name = ""
	@State private var color = Color(hex: "#4C8DF6")
	@State private var error: String?
	@State private var saving = false

	/// Manche Anbieter lehnen neue Kalender ab; anlegen bleibt möglich.
	private var refusingPreset: ProviderPreset? {
		let provider = store.connections.first { $0.id == connectionId }?.provider
		return store.providerPresets.first { $0.id == provider && !$0.supportsCalendarCreation }
	}

	var body: some View {
		DialogEditor(title: "Neuer Kalender", saveTitle: "Kalender anlegen",
		             saveIdentifier: "calendar.create", saving: saving,
		             canSave: !name.settingsTrimmed.isEmpty, hasChanges: !name.isEmpty,
		             error: error, save: create) {
			DialogField("Name") {
				TextField("Name", text: $name, prompt: dsPrompt("z. B. Projekte"))
					.accessibilityLabel("Name")
					.dsField()
			}
			ColorPicker("Farbe", selection: $color, supportsOpacity: false)
				.frame(minHeight: DS.touchTarget)
			if let preset = refusingPreset {
				Label("\(preset.label) erlaubt neue Kalender meist nicht. Lege ihn direkt dort an oder wähle eine andere Verbindung.",
				      systemImage: "exclamationmark.triangle")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.warning)
			} else {
				Text("Der Kalender wird auch beim Anbieter angelegt.")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
		}
		.presentationDetents([.medium, .large])
		.task {
			if store.providerPresets.isEmpty { await store.loadProviderPresets() }
		}
	}

	private func create() {
		guard !name.settingsTrimmed.isEmpty, !saving else { return }
		saving = true
		error = nil
		Task {
			error = await store.createCalendar(
				connectionId: connectionId, name: name.settingsTrimmed, color: hexString(from: color))
			saving = false
			if error == nil { dismiss() }
		}
	}
}

// MARK: – Kategorien

/// Aufgaben-Kategorien wie auf dem Mac direkt in der Liste: Farbe wählen,
/// umbenennen, löschen und unten eine neue anlegen.
struct CategoriesPage: View {
	@Environment(SettingsContext.self) private var context
	private var store: any DialogSettingsStore { context.store }

	@State private var newName = ""
	@State private var newColor = Color(hex: "#4C8DF6")
	@State private var renaming: String?
	@State private var renameDraft = ""
	@State private var deleteTarget: String?
	@State private var error: String?
	@State private var confirmRestore = false
	/// Stand des Servers. Ohne ihn wird nichts geändert: Das Speichern ersetzt die
	/// ganze Liste und löschte sonst, was nicht geladen war.
	@State private var loaded: [TaskCategory]?
	@State private var loadError: String?
	@State private var queue: Task<Bool, Never>?

	private var rows: [TaskCategory] { loaded ?? store.categories }

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.md) {
				Text("Kategorien ordnen deine Aufgaben und geben ihnen eine Farbe.")
					.foregroundStyle(DS.textSecondary)
				if let loadError { ErrorBanner(message: loadError, retry: { Task { await load() } }) }
				if let error { ErrorBanner(message: error) }

				Group {
					ForEach(rows, id: \.name) { category in
						Divider()
						if renaming == category.name {
							renameRow(category)
						} else {
							CategoryRow(category: category, recolor: { recolor(category.name, $0) },
							            rename: {
								renameDraft = category.name
								renaming = category.name
							}, delete: { deleteTarget = category.name })
						}
					}
					if loaded?.isEmpty == true {
						Text("Keine Kategorien vorhanden.").foregroundStyle(DS.textSecondary)
					}
					Divider()
					// Große Schrift: Knopf unter das Feld.
					ViewThatFits(in: .horizontal) {
						HStack(spacing: DS.Space.sm) {
							newCategoryField
							addButton
						}
						VStack(alignment: .leading, spacing: DS.Space.sm) {
							HStack(spacing: DS.Space.sm) { newCategoryField }
							addButton
						}
					}
					Button {
						confirmRestore = true
					} label: {
						Text("Standard wiederherstellen …").frame(minHeight: 32)
					}
					.ghostButton()
				}
				.disabled(loaded == nil)
			}
			.settingsContent()
		}
		.scrollDismissesKeyboard(.interactively)
		.refreshable { await load() }
		.task { await load() }
		.alert("Standardkategorien wiederherstellen?", isPresented: $confirmRestore) {
			Button("Abbrechen", role: .cancel) {}
			Button("Standard herstellen", role: .destructive) {
				Task { await persist { _ in TaskCategories.defaults } }
			}
		} message: {
			Text("Alle eigenen Kategorien werden durch Hoch, Schule und Niedrig ersetzt.")
		}
		.alert("Kategorie löschen?", isPresented: Binding(
			get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }
		), presenting: deleteTarget) { name in
			Button("Abbrechen", role: .cancel) {}
			Button("Löschen", role: .destructive) {
				Task { await persist { $0.filter { $0.name != name } } }
			}
		} message: { name in
			Text("„\(name)“ wird entfernt; bestehende Aufgaben behalten ihren Text, verlieren aber die Kategorie-Farbe.")
		}
	}

	@ViewBuilder private var newCategoryField: some View {
		ColorPicker("Farbe der neuen Kategorie", selection: $newColor, supportsOpacity: false)
			.labelsHidden()
		TextField("Neue Kategorie", text: $newName, prompt: dsPrompt("Neue Kategorie"))
			.accessibilityLabel("Neue Kategorie")
			.submitLabel(.done)
			.onSubmit(add)
			.dsField()
	}

	private var addButton: some View {
		Button("Hinzufügen", action: add)
			.fixedSize()
			.ghostButton()
			.disabled(newName.settingsTrimmed.isEmpty)
	}

	private func renameRow(_ category: TaskCategory) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			TextField("Name", text: $renameDraft)
				.accessibilityLabel("Name")
				.submitLabel(.done)
				.onSubmit { commitRename(category) }
				.dsField()
			HStack(spacing: DS.Space.sm) {
				Button("Umbenennen") { commitRename(category) }.ghostButton()
				Button("Abbrechen") { renaming = nil }.ghostButton()
			}
		}
	}

	/// Geprüfter Name; nil mit Fehlermeldung.
	private func validName(_ raw: String, except old: String? = nil) -> String? {
		guard let name = TaskCategories.normalize(raw) else {
			error = "Ungültiger Name (leer, zu lang oder Sonderzeichen , ; \\)."
			return nil
		}
		guard !rows.contains(where: {
			$0.name != old && $0.name.caseInsensitiveCompare(name) == .orderedSame
		}) else {
			error = "Diese Kategorie gibt es schon."
			return nil
		}
		return name
	}

	private func add() {
		guard !newName.settingsTrimmed.isEmpty, let name = validName(newName) else { return }
		let category = TaskCategory(name: name, color: hexString(from: newColor))
		let typed = newName
		Task { if await persist({ $0 + [category] }), newName == typed { newName = "" } }
	}

	private func commitRename(_ category: TaskCategory) {
		guard let name = validName(renameDraft, except: category.name) else { return }
		Task {
			let saved = await persist { rows in
				rows.map { $0.name == category.name ? TaskCategory(name: name, color: $0.color) : $0 }
			}
			if saved { renaming = nil }
		}
	}

	private func recolor(_ name: String, _ hex: String) {
		Task {
			await persist { rows in
				rows.map { $0.name == name ? TaskCategory(name: name, color: hex) : $0 }
			}
		}
	}

	private func load() async {
		do {
			loaded = try await context.client.categories()
			loadError = nil
		} catch {
			loadError = error.localizedDescription
		}
		await store.loadCategories()
	}

	/// Ganze Liste ersetzen (POST /api/categories). Änderungen laufen nacheinander
	/// und setzen auf der Antwort der vorigen auf.
	@discardableResult
	private func persist(_ change: @escaping ([TaskCategory]) -> [TaskCategory]) async -> Bool {
		let previous = queue
		let task = Task { @MainActor in
			_ = await previous?.value
			guard let current = loaded else { return false }
			error = nil
			do {
				loaded = try await context.client.saveCategories(change(current))
				await store.loadCategories()
				return true
			} catch {
				self.error = error.localizedDescription
				return false
			}
		}
		queue = task
		return await task.value
	}
}

private struct CategoryRow: View {
	let category: TaskCategory
	let recolor: (String) -> Void
	let rename: () -> Void
	let delete: () -> Void

	@State private var color: Color?

	var body: some View {
		HStack(spacing: DS.Space.sm) {
			ColorPicker("Farbe von \(category.name)", selection: Binding(
				get: { color ?? Color(hex: category.color) }, set: { color = $0 }
			), supportsOpacity: false)
			.labelsHidden()
			Text(category.name)
				.font(DS.Typo.rowTitle)
				.frame(maxWidth: .infinity, alignment: .leading)
			Menu {
				Button("Umbenennen", systemImage: "pencil", action: rename)
				Button("Löschen", systemImage: "trash", role: .destructive, action: delete)
			} label: {
				Image(systemName: "ellipsis.circle")
					.frame(width: DS.touchTarget, height: DS.touchTarget)
					.contentShape(Rectangle())
			}
			.accessibilityLabel("Aktionen für \(category.name)")
		}
		.task(id: color.map(hexString)) {
			guard let color else { return }
			let hex = hexString(from: color)
			guard hex.caseInsensitiveCompare(category.color) != .orderedSame else { return }
			try? await Task.sleep(for: .milliseconds(700))
			if !Task.isCancelled { recolor(hex) }
		}
	}
}

extension String {
	/// Um Weißraum beschnittener Text (Formularfelder).
	var settingsTrimmed: String {
		trimmingCharacters(in: .whitespacesAndNewlines)
	}
}

/// Color als #rrggbb (für Kalender- und Kategorien-Farbpatches).
private func hexString(from color: Color) -> String {
	var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
	UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
	// Farben aus dem P3-Raum liegen teils außerhalb von 0 … 1.
	func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
	return String(format: "#%02X%02X%02X",
	              channel(r), channel(g), channel(b))
}

// MARK: – Umbrechendes Layout für Chips

/// Place-Layout, das Subviews zeilenweise anordnet und umbricht, sobald die
/// Breite erschöpft ist (z. B. für Chip-Reihen in Verbindungskarten).
struct SettingsFlowLayout: Layout {
	var horizontalSpacing: CGFloat = DS.Space.sm
	var verticalSpacing: CGFloat = DS.Space.xs

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
		let maxWidth = proposal.width ?? .infinity
		var x: CGFloat = 0
		var y: CGFloat = 0
		var rowHeight: CGFloat = 0
		for subview in subviews {
			let size = subview.sizeThatFits(.unspecified)
			if x > 0 && x + horizontalSpacing + size.width > maxWidth {
				x = 0
				y += rowHeight + verticalSpacing
				rowHeight = 0
			}
			x += (x > 0 ? horizontalSpacing : 0) + size.width
			rowHeight = max(rowHeight, size.height)
		}
		return CGSize(width: min(x, maxWidth), height: y + rowHeight)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
		var x = bounds.minX
		var y = bounds.minY
		var rowHeight: CGFloat = 0
		for subview in subviews {
			let size = subview.sizeThatFits(.unspecified)
			if x > bounds.minX && x + horizontalSpacing + size.width > bounds.maxX {
				x = bounds.minX
				y += rowHeight + verticalSpacing
				rowHeight = 0
			}
			subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
			x += (x > bounds.minX ? horizontalSpacing : 0) + size.width
			rowHeight = max(rowHeight, size.height)
		}
	}
}

#endif
