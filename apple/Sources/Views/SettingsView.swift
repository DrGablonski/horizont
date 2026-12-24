import HorizontKit
import SwiftUI

/// Bereiche des nativen Einstellungsfensters.
struct SettingsView: View {
	enum Area: String, CaseIterable, Identifiable {
		case appearance = "Allgemein"
		case account = "Konto"
		case sources = "Kalenderquellen"
		case categories = "Kategorien"
		case notifications = "Mitteilungen"
		case integrations = "Integrationen"

		var id: String { rawValue }

		var icon: String {
			switch self {
			case .appearance: return "gearshape"
			case .account: return "person.crop.circle"
			case .sources: return "calendar"
			case .categories: return "tag"
			case .notifications: return "bell"
			case .integrations: return "point.3.connected.trianglepath.dotted"
			}
		}

		init(saved raw: String) {
			switch raw {
			case "Verbindungen", "Kalender": self = .sources
			case "API-Zugang": self = .integrations
			default: self = Area(rawValue: raw) ?? .appearance
			}
		}
	}

	static let areaKey = "hz.settingsArea"

	@AppStorage(SettingsView.areaKey) private var savedArea = Area.appearance.rawValue
	@State private var categoryEdits = SettingsCategoryEdits()
	@State private var calendarEdits = SettingsCalendarEdits()
	@State private var tokenVisit = SettingsTokenVisit()

	private var area: Area { Area(saved: savedArea) }

	var body: some View {
		HStack(spacing: 0) {
			VStack(spacing: DS.Space.xs) {
				ForEach(Area.allCases) { item in
					AreaRow(area: item, isActive: area == item) { savedArea = item.rawValue }
				}
				Spacer()
			}
			.padding(DS.Space.md)
			.frame(width: 184)
			.frame(maxHeight: .infinity, alignment: .top)
			.background(DS.sidebar)

			Divider()

			VStack(alignment: .leading, spacing: 0) {
				Text(area.rawValue)
					.font(.title2.weight(.semibold))
					.accessibilityAddTraits(.isHeader)
					.padding(.horizontal, DS.Space.xl)
					.padding(.top, DS.Space.lg)
				switch area {
				case .appearance: AppearancePage()
				case .account: AccountPage()
				case .sources: CalendarSourcesPage(edits: calendarEdits)
				case .categories:
					SettingsPage { CategoriesSection(edits: categoryEdits) }
				case .notifications:
					SettingsPage { MacNotifySection() }
				case .integrations:
					SettingsPage {
						NotifySection()
						ApiTokenSection(visit: tokenVisit)
					}
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		}
	}
}

// MARK: – Sidebar-Zeile

/// Einstellungs-Bereich in der Sidebar (Auswahl: Akzent-Pille wie NavPill).
private struct AreaRow: View {
	let area: SettingsView.Area
	let isActive: Bool
	let action: () -> Void

	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			HStack(spacing: DS.Space.sm) {
				Image(systemName: area.icon)
					.font(.system(size: 12, weight: .medium))
					.foregroundStyle(isActive ? DS.accent : DS.textSecondary)
				Text(area.rawValue)
					.font(.callout.weight(isActive ? .semibold : .medium))
					.foregroundStyle(isActive ? DS.textPrimary : DS.textSecondary)
					.lineLimit(1)
				Spacer(minLength: 0)
			}
			.padding(.horizontal, DS.Space.md)
			.padding(.vertical, 8)
			.background(
				RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
					.fill(isActive ? DS.tintSoft : hovering ? DS.rowHover : Color.clear)
			)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(isActive ? .isSelected : [])
		.onHover { hovering = $0 }
		.animation(.easeOut(duration: 0.12), value: hovering)
		.animation(.easeOut(duration: 0.12), value: isActive)
	}
}

// MARK: – Seitenrahmen

/// Einheitlicher Seitenrahmen: Karten mittig, scrollt nur wenn nötig.
private struct SettingsPage<Content: View>: View {
	@ViewBuilder var content: Content

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.lg) {
				content
			}
			.padding(DS.Space.xl)
			.frame(maxWidth: 740, alignment: .leading)
			.frame(maxWidth: .infinity, alignment: .leading)
		}
	}
}

// MARK: – Bereich „Darstellung“

/// Darstellung und Softwareupdates.
private struct AppearancePage: View {
	@Environment(ThemeStore.self) private var theme

	var body: some View {
		SettingsPage {
			SettingsSectionCard(title: "Darstellung") {
				Picker("Darstellung", selection: Binding(
					get: { theme.design }, set: { theme.design = $0 }
				)) {
					ForEach(AppDesign.allCases) { Text($0.name).tag($0) }
				}
				.pickerStyle(.segmented)
				.labelsHidden()
				.fixedSize()
			}
			SoftwareUpdatesSection()
		}
	}
}

// MARK: – Bereich „Konto“

private struct SoftwareUpdatesSection: View {
	private var updater: MacUpdater { .shared }

	private var appVersion: String {
		let info = Bundle.main.infoDictionary
		let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
		let build = info?["CFBundleVersion"] as? String ?? "1"
		return "\(short) (\(build))"
	}

	/// Stand der letzten Update-Prüfung: Text neben dem Such-Button und
	/// ob es eine Fehlermeldung ist.
	private var updateStatus: (text: String, isError: Bool) {
		switch MacUpdater.shared.phase {
		case .checking: return ("Suche …", false)
		case .upToDate: return ("Horizont ist aktuell.", false)
		case .available(let release): return ("\(release.title) verfügbar", false)
		case .failed(let message): return (message, true)
		case .manual(_, let message): return (message, true)
		default: return ("", false)
		}
	}

	var body: some View {
		SettingsSectionCard(title: "Softwareupdates") {
			LabeledContent("Version", value: appVersion)
			Toggle("Automatisch nach Updates suchen", isOn: Binding(
				get: { updater.autoCheck },
				set: { updater.autoCheck = $0 }
			))
			HStack {
				Button("Nach Updates suchen") {
					Task { await updater.check(userInitiated: true) }
				}
				.disabled(updater.phase == .checking || updater.phase == .downloading || updater.phase == .installing)
				if updater.phase == .checking || updater.phase == .downloading || updater.phase == .installing {
					ProgressView().controlSize(.small)
				}
				Spacer()
				Text(updateStatus.text)
					.font(.caption)
					.foregroundStyle(updateStatus.isError ? DS.danger : DS.textSecondary)
			}
		}
	}
}

// MARK: – Konto

private struct AccountPage: View {
	@Environment(AuthStore.self) private var auth
	@State private var showServerChange = false
	@State private var showLogout = false

	var body: some View {
		SettingsPage {
			SettingsSectionCard(title: "Profil") {
				LabeledContent("Angemeldet als", value: auth.user?.username ?? "–")
				Button("Abmelden…") { showLogout = true }
			}
			SettingsSectionCard(title: "Server") {
				LabeledContent("Aktive Serveradresse") {
					Text(auth.client?.baseURL.absoluteString ?? auth.serverURL)
						.textSelection(.enabled)
				}
				Button("Server wechseln…") { showServerChange = true }
			}
		}
		.sheet(isPresented: $showServerChange) { ServerChangeSheet() }
		.alert("Von Horizont abmelden?", isPresented: $showLogout) {
			Button("Abbrechen", role: .cancel) {}
			Button("Abmelden", role: .destructive) {
				Task { await auth.logout() }
			}
		}
	}
}

private struct ServerChangeSheet: View {
	@Environment(AuthStore.self) private var auth
	@Environment(\.dismiss) private var dismiss
	@Environment(\.openWindow) private var openWindow
	@State private var address = ""
	@State private var confirm = false

	private var target: URL? {
		let raw = address.trimmed
		guard !raw.contains("://") || raw.hasPrefix("https://") || raw.hasPrefix("http://"),
		      let url = AuthStore.normalize(raw),
		      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
		      let host = parts.host, !host.isEmpty,
		      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
		      parts.scheme == "https" || parts.scheme == "http",
		      url.absoluteString != (auth.client?.baseURL.absoluteString ?? auth.serverURL)
		else { return nil }
		return url
	}

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			Text("Server wechseln").font(.headline)
			Text("Horizont meldet dich vom aktiven Server ab und trägt die neue Adresse im Anmeldefenster ein.")
				.foregroundStyle(.secondary)
			TextField("Neue Serveradresse", text: $address, prompt: Text("https://horizont.example"))
				.autocorrectionDisabled()
			HStack {
				Spacer()
				Button("Abbrechen", role: .cancel) { dismiss() }
				Button("Weiter") { confirm = true }
					.keyboardShortcut(.defaultAction)
					.disabled(target == nil)
			}
		}
		.padding(DS.Space.xl)
		.frame(width: 440)
		.alert("Abmelden und Server wechseln?", isPresented: $confirm, presenting: target) { url in
			Button("Abbrechen", role: .cancel) {}
			Button("Abmelden und wechseln", role: .destructive) {
				Task {
					auth.serverURL = url.absoluteString
					dismiss()
					if let window = NSApp.windows.first(where: { $0.title == "Horizont" && ($0.isVisible || $0.isMiniaturized) }) {
						window.makeKeyAndOrderFront(nil)
					} else {
						openWindow(id: "main")
					}
					await auth.logout()
				}
			}
		} message: { url in
			Text("Neue Serveradresse: \(url.absoluteString)")
		}
	}
}

// MARK: – Kalenderquellen

private struct CalendarSourcesPage: View {
	let edits: SettingsCalendarEdits

	var body: some View {
		SettingsPage { ConnectionsSection(edits: edits) }
	}
}

/// Kalender, zu deren Verbindung keine geladene Verbindung passt.
private struct CalendarGroup: Identifiable {
	let connectionId: String
	let name: String
	let calendars: [CalendarView]

	var id: String { connectionId }
}

// MARK: Kalenderzeile

/// Kompakte Zeile: Farbe, Name, Standard-Stern, Schalter und Menü.
private struct CalendarRow: View {
	let cal: CalendarView
	let edits: SettingsCalendarEdits
	let onRename: () -> Void
	let onDelete: () -> Void

	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			HStack(spacing: DS.Space.sm) {
				nameArea
				Spacer(minLength: DS.Space.sm)
				defaultButton
				switches
				actionsMenu
			}
			errorBanners
		}
	}

	@ViewBuilder
	private var nameArea: some View {
		ColorPicker("", selection: colorBinding)
			.labelsHidden()
			.help("Kalenderfarbe ändern")
		Text(cal.name)
			.font(DS.Typo.rowTitle)
			.foregroundStyle(cal.hidden ? DS.textSecondary : DS.textPrimary)
			.lineLimit(1)
			.help(cal.name)
		if !cal.writable && !cal.writeDisabled {
			Chip(text: "Server: schreibgeschützt", systemImage: "lock.fill")
		}
	}

	private var defaultButton: some View {
		Button {
			setDefault(!cal.isDefault)
		} label: {
			Image(systemName: cal.isDefault ? "star.fill" : "star")
				.foregroundStyle(cal.isDefault ? DS.accent : DS.textSecondary)
		}
		.buttonStyle(.borderless)
		// Entfernen bleibt immer möglich, Festlegen nur bei sichtbar + beschreibbar.
		.disabled(edits.preferenceBusy || (!cal.isDefault && (!cal.writable || cal.hidden)))
		.help(defaultHelp)
		.accessibilityLabel(cal.isDefault ? "Standardkalender entfernen" : "Als Standardkalender festlegen")
	}

	@ViewBuilder
	private var switches: some View {
		Toggle(isOn: visibilityBinding) {
			Text("Sichtbar").font(.caption)
		}
		.toggleStyle(.switch)
		.controlSize(.small)
		.fixedSize()
		.disabled(edits.preferenceBusy)
		Toggle(isOn: writeBinding) {
			Text("Beschreibbar").font(.caption)
		}
		.toggleStyle(.switch)
		.controlSize(.small)
		.fixedSize()
		// Bei Server-Schreibschutz bringt der lokale Schalter nichts.
		.disabled(edits.preferenceBusy || (!cal.writable && !cal.writeDisabled))
	}

	private var actionsMenu: some View {
		Menu {
			Button("Umbenennen …", action: onRename)
			Button("Löschen …", role: .destructive, action: onDelete)
		} label: {
			Image(systemName: "ellipsis.circle")
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize()
		.help("Kalender verwalten")
		.accessibilityLabel("Kalender verwalten")
	}

	@ViewBuilder
	private var errorBanners: some View {
		if let error = edits.preferenceErrors[cal.id] {
			ErrorBanner(message: error.message, retry: error.retry)
		}
		if let error = edits.colorErrors[cal.id] {
			ErrorBanner(message: error.message, retry: { saveColor(error.hex) })
		}
	}

	/// Hilfe-Text am Stern – nennt auch den Grund, warum der Kalender
	/// (noch) nicht Standard sein kann.
	private var defaultHelp: String {
		if cal.isDefault {
			return "Standardkalender entfernen"
		}
		if !cal.writable {
			return "Ein schreibgeschützter Kalender kann nicht Standard sein."
		}
		if cal.hidden {
			return "Ein ausgeblendeter Kalender kann nicht Standard sein – zuerst einblenden."
		}
		return "Als Standardkalender festlegen"
	}

	// MARK: Bindings & Aktionen

	private var visibilityBinding: Binding<Bool> {
		Binding(get: { !cal.hidden }, set: { visible in
			edits.setPreference(for: cal.id) { [store] in
				try await store.setCalendarPreference(cal.id, hidden: !visible)
			}
		})
	}

	private var writeBinding: Binding<Bool> {
		Binding(get: { cal.writable }, set: { writable in
			edits.setPreference(for: cal.id) { [store] in
				try await store.setCalendarPreference(cal.id, writeDisabled: !writable)
			}
		})
	}

	private func setDefault(_ enabled: Bool) {
		guard let client = auth.client else { return }
		edits.setPreference(for: cal.id) { [store] in
			_ = try await client.updateCalendar(id: cal.id, patch: ["isDefault": enabled])
			await store.refresh()
		}
	}

	private var colorBinding: Binding<Color> {
		Binding(
			get: {
				let hex = edits.colors[cal.id] ?? cal.colorOverride ?? cal.color
				return dsColor(hex: hex) ?? Color(hex: cal.color)
			},
			set: { color in
				guard let hex = hexString(from: color) else { return }
				saveColor(hex)
			}
		)
	}

	private func saveColor(_ hex: String) {
		guard let client = auth.client else { return }
		edits.saveColor(hex, for: cal.id, client: client, store: store)
	}
}

@MainActor
@Observable
private final class SettingsCalendarEdits {
	private(set) var colors: [String: String] = [:]
	private(set) var colorErrors: [String: (message: String, hex: String)] = [:]
	private(set) var preferenceBusy = false
	private(set) var preferenceErrors: [String: (message: String, retry: () -> Void)] = [:]
	private var savingColors: Set<String> = []

	func setPreference(for id: String, operation: @escaping @MainActor () async throws -> Void) {
		guard !preferenceBusy else { return }
		preferenceBusy = true
		preferenceErrors[id] = nil
		Task { [self] in
			defer { preferenceBusy = false }
			do {
				try await operation()
			} catch {
				preferenceErrors[id] = (error.localizedDescription, { [weak self] in
					self?.setPreference(for: id, operation: operation)
				})
			}
		}
	}

	func saveColor(_ hex: String, for id: String, client: APIClient, store: AppStore) {
		colors[id] = hex
		colorErrors[id] = nil
		guard savingColors.insert(id).inserted else { return }
		Task {
			defer { savingColors.remove(id) }
			while let color = colors[id] {
				do {
					_ = try await client.updateCalendar(id: id, patch: ["color": color])
					if colors[id] == color {
						await store.refresh()
						if colors[id] == color { colors[id] = nil }
					}
				} catch {
					guard colors[id] == color else { continue }
					colorErrors[id] = (error.localizedDescription, color)
					return
				}
			}
		}
	}
}

// MARK: Kalender-Sheets (anlegen, umbenennen, löschen)

/// Sheet: Kalender anlegen (Verbindung + Name + Farbe). Warnt, wenn der
/// Anbieter des gewählten Kontos die Kalender-Anlage meist ablehnt.
/// Lehnt der Anbieter die Anlage ab, erscheint der Fehler im Sheet.
private struct NewCalendarSheet: View {
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth
	@Environment(\.dismiss) private var dismiss

	@State private var connectionId: String
	@State private var name = ""
	@State private var color = Color(hex: "#4f7cff")
	@State private var saving = false
	@State private var errorText: String?
	@State private var presets: [ProviderPreset] = []

	/// Vorbelegt mit der Verbindung, aus deren Menü das Sheet geöffnet wurde.
	init(connectionId: String) {
		_connectionId = State(initialValue: connectionId)
	}

	/// Vorlage des Anbieters der gewählten Verbindung (nil, wenn unbekannt).
	private var selectedPreset: ProviderPreset? {
		guard let conn = store.connections.first(where: { $0.id == connectionId }) else { return nil }
		return presets.first { $0.id == conn.provider }
	}

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			Text("Neuer Kalender")
				.font(DS.Typo.cardTitle)
			Text("Legt einen neuen Kalender in einer bestehenden Verbindung an. Für ein neues Konto (iCloud, Fastmail, Nextcloud …) stattdessen eine CalDAV-Quelle anlegen.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
			Picker("Verbindung", selection: $connectionId) {
				ForEach(store.connections) { conn in
					Text(conn.role == "primary" ? "\(conn.name) (Hauptverbindung)" : conn.name)
						.tag(conn.id)
				}
			}
			settingsField("Name", text: $name, placeholder: "z. B. Projekte")
			ColorPicker("Farbe", selection: $color)
			providerHint
			if let err = errorText {
				ErrorBanner(message: err)
			}
			HStack(spacing: DS.Space.sm) {
				Spacer(minLength: DS.Space.sm)
				Button("Abbrechen") { dismiss() }
					.buttonStyle(.bordered)
					.disabled(saving)
				Button {
					create()
				} label: {
					Group {
						if saving {
							HStack(spacing: DS.Space.xs) {
								ProgressView().controlSize(.small)
								Text("Lege an…")
							}
						} else {
							Text("Anlegen")
						}
					}
					.padding(.horizontal, DS.Space.lg)
				}
				.disabled(saving || name.trimmed.isEmpty || connectionId.isEmpty)
				.primaryButton()
				.fixedSize()
			}
		}
		.padding(DS.Space.xl)
		.frame(width: 420)
		.task {
			if let client = auth.client {
				presets = (try? await client.providerPresets()) ?? []
			}
		}
	}

	/// Hinweis unter dem Formular: Warnung, wenn der Anbieter des gewählten
	/// Kontos die Kalender-Anlage meist ablehnt (Anlegen bleibt möglich),
	/// sonst der allgemeine Hinweis zum Anlege-Vorgang.
	@ViewBuilder
	private var providerHint: some View {
		if let preset = selectedPreset, !preset.supportsCalendarCreation {
			HStack(alignment: .top, spacing: DS.Space.xs) {
				Image(systemName: "exclamationmark.triangle")
					.foregroundStyle(DS.warning)
				Text("\(preset.label) erlaubt das Anlegen neuer Kalender meist nicht – lege ihn dort direkt an oder wähle eine andere Verbindung.")
					.font(.caption)
					.foregroundStyle(DS.warning)
			}
		} else {
			Text("Der Kalender wird direkt auf dem CalDAV-Server angelegt. Lehnt der Anbieter das ab, erscheint der Fehler hier.")
				.font(.caption)
				.foregroundStyle(DS.textSecondary)
		}
	}

	private func create() {
		guard !saving, let client = auth.client else { return }
		saving = true
		errorText = nil
		let target = connectionId
		let title = name.trimmed
		let hex = hexString(from: color)
		Task {
			do {
				_ = try await client.createCalendar(
					connectionId: target, name: title, color: hex,
					components: ["VEVENT", "VTODO"])
				await store.refresh()
				dismiss()
			} catch {
				errorText = error.localizedDescription
				saving = false
			}
		}
	}
}

/// Sheet: Kalender umbenennen (PATCH name; nicht jeder Server erlaubt PROPPATCH).
private struct RenameCalendarSheet: View {
	let calendar: CalendarView

	@Environment(\.dismiss) private var dismiss
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth

	@State private var name: String = ""
	@State private var saving = false
	@State private var errorText: String?

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			Text("Kalender umbenennen")
				.font(DS.Typo.cardTitle)
			settingsField("Name", text: $name)
			Text("Der Name wird nach Möglichkeit auf dem CalDAV-Server geändert; sonst merkt ihn sich Horizont lokal.")
				.font(.caption)
				.foregroundStyle(DS.textSecondary)
			if let err = errorText {
				ErrorBanner(message: err)
			}
			HStack(spacing: DS.Space.sm) {
				Spacer(minLength: DS.Space.sm)
				Button("Abbrechen") { dismiss() }
					.buttonStyle(.bordered)
					.disabled(saving)
				Button {
					rename()
				} label: {
					Group {
						if saving {
							HStack(spacing: DS.Space.xs) {
								ProgressView().controlSize(.small)
								Text("Speichere…")
							}
						} else {
							Text("Speichern")
						}
					}
					.padding(.horizontal, DS.Space.lg)
				}
				.disabled(saving || name.trimmed.isEmpty)
				.primaryButton()
				.fixedSize()
			}
		}
		.padding(DS.Space.xl)
		.frame(width: 420)
		.task { name = calendar.name }
	}

	private func rename() {
		guard !saving, let client = auth.client else { return }
		saving = true
		errorText = nil
		let title = name.trimmed
		Task {
			do {
				_ = try await client.updateCalendar(id: calendar.id, patch: ["name": title])
				await store.refresh()
				dismiss()
			} catch {
				errorText = error.localizedDescription
				saving = false
			}
		}
	}
}

/// Sheet: Kalender löschen — sicherheitshalber nur bei exakt getipptem Namen.
private struct DeleteCalendarSheet: View {
	let calendar: CalendarView

	@Environment(\.dismiss) private var dismiss
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth

	@State private var typed = ""
	@State private var deleting = false
	@State private var errorText: String?

	private var confirmed: Bool { typed.trimmed == calendar.name }

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			Text("Kalender löschen?")
				.font(DS.Typo.cardTitle)
			Text("„\(calendar.name)“ wird auf dem CalDAV-Server gelöscht — Termine und Aufgaben darin sind endgültig verloren.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
			VStack(alignment: .leading, spacing: DS.Space.xs) {
				Text("Zur Bestätigung den exakten Namen „\(calendar.name)“ eintippen")
					.font(DS.Typo.metaStrong)
					.foregroundStyle(DS.textSecondary)
				TextField("Name bestätigen", text: $typed)
					.autocorrectionDisabled()
			}
			if let err = errorText {
				ErrorBanner(message: err)
			}
			HStack(spacing: DS.Space.sm) {
				Button("Abbrechen") { dismiss() }
					.buttonStyle(.bordered)
					.disabled(deleting)
				Spacer(minLength: DS.Space.sm)
				Button(deleting ? "Lösche…" : "Endgültig löschen", role: .destructive) {
					remove()
				}
				.buttonStyle(.bordered)
				.disabled(deleting || !confirmed)
			}
		}
		.padding(DS.Space.xl)
		.frame(width: 420)
	}

	private func remove() {
		guard !deleting, let client = auth.client else { return }
		deleting = true
		errorText = nil
		let name = calendar.name
		Task {
			do {
				try await client.deleteCalendar(id: calendar.id, name: name)
				await store.refresh()
				dismiss()
			} catch {
				errorText = error.localizedDescription
				deleting = false
			}
		}
	}
}

private struct SettingsLoading: View {
	let label: String

	init(_ label: String) { self.label = label }

	var body: some View {
		ProgressView(label).controlSize(.small)
	}
}

// MARK: – Sektionskarte

/// Einheitliche Sektionskarte mit Titel (dsCard-Fläche im Web-Look).
private struct SettingsSectionCard<Content: View>: View {
	let title: String
	@ViewBuilder var content: Content

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			Text(title)
				.font(DS.Typo.cardTitle)
				.foregroundStyle(DS.textPrimary)
			content
		}
		.padding(DS.Space.lg)
		.frame(maxWidth: .infinity, alignment: .leading)
		.dsCard()
	}
}

// MARK: – CalDAV-Verbindungen

/// Eine Karte pro Verbindung, darin direkt ihre Kalender.
private struct ConnectionsSection: View {
	let edits: SettingsCalendarEdits

	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth

	@State private var results: [String: TestResult] = [:]
	@State private var errors: [String: String] = [:]
	@State private var testing: Set<String> = []

	// Anbieter-Vorlagen (Presets vom Server, einmal geladen).
	@State private var presets: [ProviderPreset] = []
	@State private var loaded = false
	@State private var loading = false

	// Inline-Bearbeitung (id der gerade bearbeiteten Verbindung).
	@State private var editingId: String?
	@State private var editName = ""
	@State private var editUrl = ""
	@State private var editUsername = ""
	@State private var editPassword = ""
	@State private var editPresetId: String?
	@State private var editUsernameLabel = ""
	@State private var editSaving = false
	@State private var editError: String?

	// Hochstufen zur Hauptverbindung (mit Bestätigungsdialog).
	@State private var primaryCandidate: ConnectionView?

	// Löschen mit Bestätigung.
	@State private var deleteCandidate: ConnectionView?
	@State private var deleting = false

	// Kalender-Sheets (anlegen, umbenennen, löschen).
	@State private var newCalendarTarget: ConnectionView?
	@State private var renameCalendar: CalendarView?
	@State private var deleteCalendar: CalendarView?

	// Neues Formular (aufklappbar).
	@State private var showNew = false
	@State private var newName = ""
	@State private var newUrl = ""
	@State private var newUsername = ""
	@State private var newPassword = ""
	@State private var newPresetId: String?
	@State private var newUsernameLabel = ""
	@State private var newMakePrimary = false
	@State private var newSaving = false
	@State private var newTesting = false
	@State private var newError: String?
	@State private var newFormResult: TestResult?

	var body: some View {
		contentWithSheets
			.confirmationDialog(
				"„\(deleteCandidate?.name ?? "")“ wirklich löschen?",
				isPresented: Binding(
					get: { deleteCandidate != nil },
					set: { presenting in if !presenting { deleteCandidate = nil } }
				),
				titleVisibility: .visible,
				presenting: deleteCandidate
			) { connection in
				Button("Löschen", role: .destructive) { confirmDelete(connection) }
			} message: { _ in
				Text("Die Verbindung wird aus Horizont entfernt. Die Daten bleiben in CalDAV erhalten.")
			}
			.confirmationDialog(
				"„\(primaryCandidate?.name ?? "")“ zur Hauptverbindung machen?",
				isPresented: Binding(
					get: { primaryCandidate != nil },
					set: { presenting in if !presenting { primaryCandidate = nil } }
				),
				titleVisibility: .visible,
				presenting: primaryCandidate
			) { connection in
				Button("Zur Hauptverbindung machen") { confirmPrimary(connection) }
			} message: { connection in
				promoteMessage(connection)
			}
	}

	private var contentWithSheets: some View {
		content
			.task {
				await loadConnections()
				await loadPresets()
			}
			.task { await store.loadCalendars() }
			.sheet(item: $newCalendarTarget) { conn in NewCalendarSheet(connectionId: conn.id) }
			.sheet(item: $renameCalendar) { cal in RenameCalendarSheet(calendar: cal) }
			.sheet(item: $deleteCalendar) { cal in DeleteCalendarSheet(calendar: cal) }
	}

	private var content: some View {
		VStack(alignment: .leading, spacing: DS.Space.lg) {
			Text("Neue Einträge landen im Standardkalender (Stern) oder im ersten geeigneten Kalender der Hauptverbindung. Ausblenden oder Schreibschutz entfernt die Standardwahl.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
			statusMessages
			// Karten auch bei Lade-/Fehlerzustand zeigen, damit Kalender nicht verschwinden.
			ForEach(store.connections) { conn in
				connectionCard(conn)
			}
			ForEach(orphanGroups) { group in
				orphanCard(group)
			}
			if actionsAvailable {
				newSourceCard
			}
		}
	}

	/// Verbindungsaktionen nur mit erfolgreich geladener Liste.
	private var actionsAvailable: Bool {
		loaded && !loading && store.connectionsError == nil
	}

	@ViewBuilder
	private var statusMessages: some View {
		if let error = store.connectionsError {
			ErrorBanner(message: error, retry: { Task { await loadConnections() } })
		} else if !loaded || loading {
			SettingsLoading("Verbindungen werden geladen …")
		} else if store.connections.isEmpty && !showNew {
			Text("Noch keine CalDAV-Quelle eingerichtet.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
		}
		if let error = store.calendarsError {
			ErrorBanner(message: error, retry: { Task { await store.refresh() } })
		}
	}

	private var orphanGroups: [CalendarGroup] {
		var known = Set(store.connections.map(\.id))
		var groups: [CalendarGroup] = []
		for cal in store.calendars where known.insert(cal.connectionId).inserted {
			groups.append(CalendarGroup(connectionId: cal.connectionId,
			                            name: cal.connectionName ?? "Unbekannte Verbindung",
			                            calendars: calendars(of: cal.connectionId)))
		}
		return groups
	}

	private func calendars(of connectionId: String) -> [CalendarView] {
		store.calendars.filter { $0.connectionId == connectionId }
	}

	private func loadConnections() async {
		guard !loading else { return }
		loading = true
		defer { loading = false }
		await store.loadConnections()
		loaded = store.connectionsError == nil && !Task.isCancelled
	}

	// MARK: Karte pro Verbindung

	/// Kopf, Teststatus, ggf. Inline-Formular und die Kalender der Verbindung.
	private func connectionCard(_ conn: ConnectionView) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			connectionHeader(conn)
			connectionStatus(conn)
			if editingId == conn.id {
				editForm(for: conn)
			}
			calendarList(calendars(of: conn.id))
		}
		.padding(DS.Space.lg)
		.frame(maxWidth: .infinity, alignment: .leading)
		.dsCard()
	}

	private func orphanCard(_ group: CalendarGroup) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text(group.name)
				.font(DS.Typo.cardTitle)
				.foregroundStyle(DS.textPrimary)
				.lineLimit(1)
			calendarList(group.calendars)
		}
		.padding(DS.Space.lg)
		.frame(maxWidth: .infinity, alignment: .leading)
		.dsCard()
	}

	private func connectionHeader(_ conn: ConnectionView) -> some View {
		HStack(alignment: .top, spacing: DS.Space.sm) {
			VStack(alignment: .leading, spacing: DS.Space.xxs) {
				HStack(spacing: DS.Space.sm) {
					Text(conn.name)
						.font(DS.Typo.cardTitle)
						.foregroundStyle(DS.textPrimary)
						.lineLimit(1)
					if conn.role == "primary" && store.connections.count > 1 {
						Chip(text: "Hauptverbindung", color: DS.accent)
					}
					if !conn.hasPassword {
						Chip(text: "Kein Passwort gesetzt", color: DS.warning,
						     systemImage: "exclamationmark.triangle.fill")
					}
				}
				Text("\(conn.username) · \(conn.url)")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
					.lineLimit(1)
					.truncationMode(.middle)
					.help(conn.url)
			}
			Spacer(minLength: DS.Space.sm)
			// Während der Bearbeitung zählt nur das Formular.
			if editingId != conn.id {
				connectionMenu(conn)
			}
		}
	}

	private func connectionMenu(_ conn: ConnectionView) -> some View {
		Menu {
			Button("Verbindung testen") { test(conn) }
				.disabled(testing.contains(conn.id))
			Button("Bearbeiten …") { beginEdit(conn) }
			if conn.role != "primary" {
				Button("Zur Hauptverbindung machen") { primaryCandidate = conn }
			}
			Button("Neuer Kalender …") { newCalendarTarget = conn }
			Divider()
			Button("Löschen …", role: .destructive) { deleteCandidate = conn }
				.disabled(deleting)
		} label: {
			Image(systemName: "ellipsis.circle")
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.fixedSize()
		.disabled(!actionsAvailable)
		.help("Verbindung verwalten")
		.accessibilityLabel("Verbindung verwalten")
	}

	/// Laufender Test, Testergebnis bzw. Fehler der Verbindung.
	@ViewBuilder
	private func connectionStatus(_ conn: ConnectionView) -> some View {
		if testing.contains(conn.id) {
			SettingsLoading("Teste…")
		}
		if let res = results[conn.id], res.ok {
			Chip(text: "Verbunden, \(res.calendars?.count ?? 0) Kalender",
			     color: DS.success, systemImage: "checkmark.circle.fill")
		}
		if let err = errors[conn.id] {
			ErrorBanner(message: err, retry: { test(conn) })
		}
	}

	@ViewBuilder
	private func calendarList(_ calendars: [CalendarView]) -> some View {
		Divider()
		if calendars.isEmpty {
			if store.calendarsError != nil {
				Text("Kalender konnten nicht geladen werden.").foregroundStyle(.secondary)
			} else if !store.calendarsLoaded {
				SettingsLoading("Kalender werden geladen …")
			} else {
				Text("Keine Kalender in dieser Quelle.").foregroundStyle(.secondary)
			}
		}
		ForEach(calendars) { cal in
			if cal.id != calendars.first?.id {
				Divider()
			}
			CalendarRow(cal: cal, edits: edits,
			            onRename: { renameCalendar = cal },
			            onDelete: { deleteCalendar = cal })
		}
	}

	// MARK: Inline-Bearbeitung

	/// Bearbeitungsformular innerhalb der Karte (leeres Passwort = gespeichertes behalten).
	@ViewBuilder
	private func editForm(for conn: ConnectionView) -> some View {
		Divider()
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			ProviderChips(presets: presets, selection: $editPresetId,
			              usernameLabel: $editUsernameLabel, url: $editUrl,
			              name: $editName)
			settingsField("Name", text: $editName)
			settingsField("URL", text: $editUrl, placeholder: "https://…")
			settingsField(editUsernameLabel.isEmpty ? "Benutzername" : editUsernameLabel,
			              text: $editUsername)
			settingsField("Passwort", text: $editPassword, secure: true,
			              placeholder: "●●●● (leer lassen = behalten)")
			if let err = editError {
				Text(err).font(.caption).foregroundStyle(DS.danger)
			}
			HStack(spacing: DS.Space.sm) {
				Button {
					saveEdit(conn)
				} label: {
					Text("Speichern").padding(.horizontal, DS.Space.lg)
				}
				.disabled(editSaving || editName.trimmed.isEmpty || editUrl.trimmed.isEmpty)
				.primaryButton()
				.fixedSize()
				Button("Abbrechen") { cancelEdit() }
					.buttonStyle(.bordered)
					.disabled(editSaving)
			}
		}
	}

	private func beginEdit(_ conn: ConnectionView) {
		editingId = conn.id
		editName = conn.name
		editUrl = conn.url
		editUsername = conn.username
		editPassword = ""
		editError = nil
		editPresetId = conn.provider == "generic" ? nil : conn.provider
		editUsernameLabel = presets.first(where: { $0.id == conn.provider })?.usernameLabel ?? ""
	}

	private func cancelEdit() {
		editingId = nil
		editPassword = ""
		editError = nil
	}

	/// Verbindung speichern; der Anbieter (ProviderChips-Wahl) wird mitgenommen,
	/// ohne Wahl gilt "generic" (keine Vorlage).
	private func saveEdit(_ conn: ConnectionView) {
		guard !editSaving else { return }
		editSaving = true
		editError = nil
		let name = editName.trimmed
		let urlValue = editUrl.trimmed
		let username = editUsername.trimmed
		let password = editPassword
		let provider = editPresetId ?? "generic"
		Task {
			let err = await store.updateConnection(
				id: conn.id, name: name, url: urlValue, username: username,
				password: password, provider: provider)
			editSaving = false
			if let err {
				editError = err
			} else {
				cancelEdit()
				results.removeValue(forKey: conn.id)
				await store.refresh()
			}
		}
	}

	// MARK: Löschen

	private func confirmDelete(_ conn: ConnectionView) {
		guard !deleting else { return }
		deleting = true
		Task {
			let err = await store.deleteConnection(id: conn.id)
			deleting = false
			deleteCandidate = nil
			results.removeValue(forKey: conn.id)
			errors.removeValue(forKey: conn.id)
			if let err {
				errors[conn.id] = err
			} else {
				await store.refresh()
			}
		}
	}

	// MARK: Hauptverbindung

	@ViewBuilder
	private func promoteMessage(_ connection: ConnectionView) -> some View {
		if let previous = store.connections.first(where: { $0.role == "primary" }) {
			Text("Workflows und neue Einträge ohne Standardkalender verwenden dann „\(connection.name)“. Die Workflows von „\(previous.name)“ werden ausgeblendet und sind nach einem erneuten Rollenwechsel wieder sichtbar.")
		} else {
			Text("Workflows und neue Einträge ohne Standardkalender verwenden dann „\(connection.name)“.")
		}
	}

	/// Rollenwechsel bestätigen; ein Fehler landet in der Verbindungskarte.
	private func confirmPrimary(_ conn: ConnectionView) {
		let id = conn.id
		Task {
			let err = await store.setPrimaryConnection(id)
			primaryCandidate = nil
			if let err {
				errors[id] = err
			} else {
				await store.refresh()
			}
		}
	}

	// MARK: Neu anlegen

	/// Aufklappbare „CalDAV-Quelle anlegen"-Karte mit Feldern + „Erst testen".
	@ViewBuilder
	private var newSourceCard: some View {
		if showNew {
			VStack(alignment: .leading, spacing: DS.Space.sm) {
				HStack {
					Text("CalDAV-Quelle anlegen")
						.font(DS.Typo.rowTitle)
						.foregroundStyle(DS.textPrimary)
					Spacer()
					Button {
						resetNewForm()
					} label: {
						Image(systemName: "xmark")
					}
					.buttonStyle(.borderless)
					.help("Abbrechen")
				}
				ProviderChips(presets: presets, selection: $newPresetId,
				              usernameLabel: $newUsernameLabel, url: $newUrl,
				              name: $newName)
				settingsField("Name", text: $newName, placeholder: "z. B. iCloud")
				settingsField("URL", text: $newUrl, placeholder: "https://…")
				settingsField(newUsernameLabel.isEmpty ? "Benutzername" : newUsernameLabel,
				              text: $newUsername, placeholder: "E-Mail")
				settingsField("Passwort", text: $newPassword, secure: true,
				              placeholder: "App-spezifisches Passwort")
				if store.connections.isEmpty {
					Text("Die erste Verbindung wird automatisch Hauptverbindung.")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
				} else {
					VStack(alignment: .leading, spacing: DS.Space.xs) {
						Toggle("Als Hauptverbindung verwenden", isOn: $newMakePrimary)
						Text("Workflows und neue Einträge ohne Standardkalender kommen dann aus dieser Verbindung. Die bisherige Hauptverbindung wird Zusatzverbindung.")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					}
				}
				if let res = newFormResult {
					ResultBanner(
						ok: res.ok,
						title: res.ok
							? "Verbindung funktioniert."
							: "Verbindungstest fehlgeschlagen.",
						detail: res.ok
							? "Gefundene Kalender: \(res.calendars?.count ?? 0)"
							: res.error)
				}
				if let err = newError {
					ErrorBanner(message: err)
				}
				HStack(spacing: DS.Space.sm) {
					Button {
						createConnection()
					} label: {
						Text("Speichern").padding(.horizontal, DS.Space.lg)
					}
					.disabled(newSaving || newTesting
					          || newName.trimmed.isEmpty || newUrl.trimmed.isEmpty
					          || newUsername.trimmed.isEmpty || newPassword.isEmpty)
					.primaryButton()
					.fixedSize()
					Button {
						testNewForm()
					} label: {
						if newTesting {
							HStack(spacing: DS.Space.xs) {
								ProgressView().controlSize(.small)
								Text("Teste…")
							}
						} else {
							Text("Erst testen")
						}
					}
					.buttonStyle(.bordered)
					.disabled(newSaving || newTesting
					          || newUrl.trimmed.isEmpty || newUsername.trimmed.isEmpty
					          || newPassword.isEmpty)
				}
			}
			.padding(DS.Space.lg)
			.frame(maxWidth: .infinity, alignment: .leading)
			.dsCard()
		} else {
			Button {
				showNew = true
			} label: {
				Label("CalDAV-Quelle anlegen", systemImage: "plus")
			}
			.buttonStyle(.bordered)
		}
	}

	/// Verbindung anlegen: Anbieter-Wahl (sonst "generic") und Hauptverbindung-
	/// Wahl gehen direkt in den POST – kein nachträgliches Hochstufen mehr.
	private func createConnection() {
		guard !newSaving else { return }
		newSaving = true
		newError = nil
		newFormResult = nil
		let name = newName.trimmed
		let urlValue = newUrl.trimmed
		let username = newUsername.trimmed
		let password = newPassword
		let provider = newPresetId ?? "generic"
		let makePrimary = newMakePrimary
		Task {
			let err = await store.createConnection(
				name: name, url: urlValue, username: username, password: password,
				provider: provider, makePrimary: makePrimary)
			newSaving = false
			if let err {
				newError = err
			} else {
				resetNewForm()
				await store.refresh()
			}
		}
	}

	private func resetNewForm() {
		showNew = false
		newName = ""
		newUrl = ""
		newUsername = ""
		newPassword = ""
		newPresetId = nil
		newUsernameLabel = ""
		newMakePrimary = false
		newError = nil
		newFormResult = nil
	}


	/// Testet die Formularwerte, ohne sie zu speichern.
	private func testNewForm() {
		guard !newTesting else { return }
		newTesting = true
		newError = nil
		newFormResult = nil
		let urlValue = newUrl.trimmed
		let username = newUsername.trimmed
		let password = newPassword
		Task {
			newFormResult = await store.testConnection(
				url: urlValue, username: username, password: password)
			newTesting = false
		}
	}

	private func loadPresets() async {
		guard presets.isEmpty, let client = auth.client else { return }
		presets = (try? await client.providerPresets()) ?? []
	}

	// MARK: Testen

	/// Verbindung testen; Ergebnis und Fehler erscheinen in der Karte.
	private func test(_ conn: ConnectionView) {
		guard !testing.contains(conn.id) else { return }
		testing.insert(conn.id)
		errors.removeValue(forKey: conn.id)
		results.removeValue(forKey: conn.id)
		Task {
			let res = await store.testConnection(id: conn.id)
			testing.remove(conn.id)
			if let res, res.ok {
				results[conn.id] = res
				await store.loadCalendars()
			} else {
				errors[conn.id] = res?.error ?? "Verbindung fehlgeschlagen."
			}
		}
	}
}

/// Anbieter-Chips fürs Verbindungsformular: übernehmen URL und Feldbeschriftung
/// und füllen bei leerem Namensfeld die Provider-Beschriftung.
/// Google ist nur ein Hinweis-Chip (kein Standard-CalDAV, nicht wählbar).
private struct ProviderChips: View {
	let presets: [ProviderPreset]
	@Binding var selection: String?
	@Binding var usernameLabel: String
	@Binding var url: String
	/// Optionales Namensfeld: wird bei leerem Feld mit der Provider-Beschriftung gefüllt.
	var name: Binding<String>? = nil

	private var selectable: [ProviderPreset] { presets.filter { $0.id != "google" } }
	private var googleHint: ProviderPreset? { presets.first(where: { $0.id == "google" }) }

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			FlowLayout(spacing: DS.Space.xs) {
				ForEach(selectable) { preset in
					Chip(text: preset.label,
					     color: selection == preset.id ? DS.accent : DS.textSecondary,
					     systemImage: selection == preset.id ? "checkmark" : nil)
						.onTapGesture { choose(preset) }
				}
				if let google = googleHint {
					Chip(text: google.label, color: DS.warning, systemImage: "info.circle")
						.help(google.hint)
				}
			}
			if let selected = presets.first(where: { $0.id == selection }) {
				HStack(spacing: DS.Space.xs) {
					Text(selected.hint)
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textSecondary)
					// Anbieter, der Kalender-Anlage typischerweise ablehnt (z. B. iCloud).
					if !selected.supportsCalendarCreation {
						Chip(text: "Keine Kalender-Anlage")
					}
				}
			}
		}
	}

	/// Nochmal antippen hebt die Wahl auf (zurück zu „eigene URL").
	private func choose(_ preset: ProviderPreset) {
		if selection == preset.id {
			selection = nil
			usernameLabel = ""
		} else {
			selection = preset.id
			url = preset.url
			usernameLabel = preset.usernameLabel
			// Leeres Namensfeld mit der Provider-Beschriftung füllen.
			if let name, name.wrappedValue.trimmed.isEmpty {
				name.wrappedValue = preset.label
			}
		}
	}
}

/// Beschriftiertes Formularfeld (Label über Eingabe) für Settings-Formulare.
@ViewBuilder
private func settingsField(_ label: String, text: Binding<String>,
                           secure: Bool = false, placeholder: String = "") -> some View {
	VStack(alignment: .leading, spacing: DS.Space.xs) {
		Text(label)
			.font(DS.Typo.metaStrong)
			.foregroundStyle(DS.textSecondary)
		if secure {
			SecureField(placeholder, text: text)
				.autocorrectionDisabled()
		} else {
			TextField(placeholder, text: text)
				.autocorrectionDisabled()
		}
	}
}

// MARK: – Aufgaben-Benachrichtigungen

/// Webhook-Konfiguration für die Aufgaben-Zusammenfassung (Parität zur Web-App).
private struct NotifySection: View {
	@Environment(AppStore.self) private var store

	// Arbeitskopie der Konfiguration (wird aus store.notify initialisiert).
	@State private var frequency: NotifyFrequency = .manual
	@State private var time = "08:00"
	@State private var weekday = 0
	@State private var intervalHours = 3
	@State private var url = ""
	@State private var token = ""
	@State private var prompt = ""
	@State private var selectedCategories: Set<String> = []
	@State private var seeded = false
	@State private var loading = false
	@State private var categoriesLoaded = false
	@State private var showSendConfirm = false

	@State private var saving = false
	@State private var saveError: String?
	@State private var savedFlash = false
	@State private var testingSend = false
	@State private var testResult: NotifyTestResult?
	@State private var sendingNow = false
	@State private var sendResult: NotifySendResult?

	private let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]

	/// Zeitfeld wird nur für tägliche/wöchentliche Läufe benötigt.
	private var showsTime: Bool { frequency == .daily || frequency == .weekly }

	private var working: Bool { saving || testingSend || sendingNow }

	private var savedTarget: String? {
		guard store.notifyError == nil, !loading,
		      let notify = store.notify, notify.hasToken,
		      let url = notify.url, validWebhookURL(url)
		else { return nil }
		return url
	}

	private var testTarget: String? {
		guard validWebhookURL(url.trimmed) else { return nil }
		return url.trimmed
	}

	private var canSendNow: Bool {
		guard !working, seeded, let notify = store.notify, let savedTarget else { return false }
		return token.isEmpty && url == savedTarget &&
			frequency == notify.frequency && time == notify.time && weekday == notify.weekday &&
			intervalHours == notify.intervalHours && prompt == notify.prompt &&
			selectedCategories == Set(notify.categories)
	}

	private func validWebhookURL(_ value: String) -> Bool {
		guard let parts = URLComponents(string: value),
		      let host = parts.host, !host.isEmpty else { return false }
		return parts.scheme?.lowercased() == "https" || parts.scheme?.lowercased() == "http"
	}

	var body: some View {
		SettingsSectionCard(title: "Webhook für Aufgaben") {
			if let error = store.notifyError {
				ErrorBanner(message: error, retry: { Task { await loadNotify() } })
			} else if let notify = store.notify, seeded, !loading {
				Group {
					addressField
					tokenField(notify)
					messageField
					categoriesField
					scheduleField
				}
				.disabled(working)

				if let err = saveError {
					ErrorBanner(message: err)
				}
				if savedFlash {
					ResultBanner(ok: true, title: "Benachrichtigung gespeichert.", detail: nil)
				}
				if let res = testResult {
					ResultBanner(
						ok: res.ok,
						title: res.ok ? "Webhook angenommen." : "Webhook-Test fehlgeschlagen.",
						detail: res.ok
							? Self.detail(forStatus: res.status, outcome: res.outcome,
							              fallback: "Die Nachricht sollte jetzt beim Empfänger angekommen sein.")
							: res.error)
				}
				if let res = sendResult {
					ResultBanner(
						ok: res.ok,
						title: res.ok
							? "Nachricht gesendet."
							: (res.skipped == true ? "Nichts gesendet." : "Senden fehlgeschlagen."),
						detail: res.ok
							? Self.detail(forStatus: res.status, outcome: res.outcome, fallback: nil)
							: (res.error ?? res.outcome))
				}

				if let run = notify.lastRun {
					Text("Letzter Lauf: \(run.date) · \(run.status)")
						.font(DS.Typo.meta)
						.foregroundStyle(DS.textTertiary)
				}

				Button {
					save()
				} label: {
					Text(saving ? "Wird gespeichert …" : "Speichern")
						.padding(.horizontal, DS.Space.lg)
				}
				.disabled(working || !categoriesLoaded || store.categoriesError != nil ||
				          (showsTime && !isValidTime(time)))
				.primaryButton()
				.fixedSize()

				Divider()

				LabeledContent("Testziel", value: testTarget ?? "Keine gültige Adresse")
				Button(testingSend ? "Wird gesendet …" : "Testnachricht senden") { sendTest() }
					.disabled(working || testTarget == nil ||
					          (token.trimmed.isEmpty && !notify.hasToken))

				LabeledContent("Gespeichertes Versandziel", value: savedTarget ?? "Kein Ziel eingerichtet")
				if savedTarget != nil && !canSendNow && !working {
					Text("Speichere die Änderungen, um offene Aufgaben zu senden.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				Button(sendingNow ? "Wird gesendet …" : "Offene Aufgaben jetzt senden…") {
					showSendConfirm = true
				}
				.disabled(!canSendNow)
			} else {
				SettingsLoading("Webhook wird geladen …")
			}
		}
		.task {
			await loadNotify()
			await loadCategories()
		}
		.alert("Offene Aufgaben senden?", isPresented: $showSendConfirm, presenting: savedTarget) { target in
			Button("Abbrechen", role: .cancel) {}
			Button("Senden") { sendNow(to: target) }
		} message: { target in
			Text("Empfänger: \(target)")
		}
	}

	private func loadNotify() async {
		guard !loading else { return }
		loading = true
		defer { loading = false }
		await store.loadNotify()
		if let notify = store.notify, store.notifyError == nil, !seeded {
			seed(from: notify)
		}
	}

	private func loadCategories() async {
		categoriesLoaded = false
		await store.loadCategories()
		categoriesLoaded = store.categoriesError == nil && !Task.isCancelled
	}

	// MARK: Formularfelder

	private var addressField: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text("Webhook-URL")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			TextField("https://…", text: $url)
				.autocorrectionDisabled()
			if let parts = splitSuggestion {
				Button("Zugriffsschlüssel aus der Adresse übernehmen") {
					url = parts.url
					token = parts.token
				}
				.buttonStyle(.bordered)
				.controlSize(.small)
			}
			Text("Adresse des Dienstes, der die Nachrichten empfängt — alles direkt vor dem Zugriffsschlüssel.")
				.font(.caption)
				.foregroundStyle(DS.textSecondary)
		}
	}

	private func tokenField(_ notify: NotifyConfigView) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text("Zugriffsschlüssel (Token)")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			SecureField(notify.hasToken
			            ? "Gespeichert — leer lassen, um ihn zu behalten"
			            : "Der geheime Teil am Ende der Webhook-URL",
			            text: $token)
				.autocorrectionDisabled()
			Text(notify.hasToken
			      ? "Ein Zugriffsschlüssel ist gespeichert — neu ausfüllen, um ihn zu ersetzen."
			      : "Noch kein Zugriffsschlüssel — du bekommst ihn zusammen mit der Webhook-URL.")
				.font(.caption)
				.foregroundStyle(DS.textSecondary)
		}
	}

	private var messageField: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text("Nachricht ({{body}} = Aufgaben, {{stand}} = Stand)")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			TextField("z. B. Deine offenen Aufgaben (Stand {{stand}}): {{body}}",
			          text: $prompt, axis: .vertical)
				.lineLimit(3)
				.autocorrectionDisabled()
		}
	}

	private var categoriesField: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text("Kategorien")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			if let error = store.categoriesError {
				ErrorBanner(message: error, retry: { Task { await loadCategories() } })
			} else if !categoriesLoaded {
				SettingsLoading("Kategorien werden geladen …")
			} else if store.categories.isEmpty {
				Text("Keine Kategorien vorhanden.").foregroundStyle(.secondary)
			} else {
				FlowLayout(spacing: DS.Space.sm) {
					ForEach(store.categories, id: \.name) { cat in
						categoryChip(cat)
					}
				}
			}
		}
	}

	private var scheduleField: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text("Automatisch senden")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			Picker("Automatisch senden", selection: $frequency) {
				Text("Aus").tag(NotifyFrequency.manual)
				Text("Täglich").tag(NotifyFrequency.daily)
				Text("Wöchentlich").tag(NotifyFrequency.weekly)
				Text("Intervall").tag(NotifyFrequency.interval)
			}
			.pickerStyle(.segmented)
			.labelsHidden()

			if showsTime {
				sendTimeField
			}

			if frequency == .weekly {
				Picker("Wochentag", selection: $weekday) {
					ForEach(0..<7, id: \.self) { idx in
						Text(weekdayNames[idx]).tag(idx)
					}
				}
			}

			if frequency == .interval {
				Stepper("\(intervalHours) Stunden", value: $intervalHours, in: 1...23)
			}
		}
	}

	private var sendTimeField: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text("Sendezeit")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			TextField("Zeit (HH:MM)", text: $time)
				.frame(maxWidth: 140)
				.autocorrectionDisabled()
			if !isValidTime(time) {
				Text("Format: HH:MM (z. B. 07:30)")
					.font(.caption)
					.foregroundStyle(DS.danger)
			}
		}
	}

	/// Togglebarer Kategorien-Chip im Chip-Look des Design-Systems.
	private func categoryChip(_ cat: TaskCategory) -> some View {
		let color = dsColor(hex: cat.color) ?? DS.accent
		let on = selectedCategories.contains(cat.name)
		return Button {
			if on {
				selectedCategories.remove(cat.name)
			} else {
				selectedCategories.insert(cat.name)
			}
		} label: {
			HStack(spacing: DS.Space.xs) {
				if on {
					Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold))
				}
				Text(cat.name).font(DS.Typo.chip)
			}
			.foregroundStyle(on ? color : DS.textSecondary)
			.padding(.horizontal, 7)
			.padding(.vertical, 3)
			.background(Capsule().fill(on ? color.opacity(0.16) : DS.fillSubtle))
			.overlay(
				Capsule().strokeBorder(on ? color.opacity(0.5) : Color.clear, lineWidth: 1)
			)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	/// Arbeitskopie aus der geladenen Konfiguration füllen (nur einmal).
	private func seed(from notify: NotifyConfigView) {
		frequency = notify.frequency
		time = notify.time
		weekday = notify.weekday
		intervalHours = notify.intervalHours
		url = notify.url ?? ""
		token = ""          // Klartext-Token gibt der Server nie zurück
		prompt = notify.prompt
		selectedCategories = Set(notify.categories)
		seeded = true
	}

	/// Speichern über store.saveNotify; Erfolg = grüner Hinweistext, Fehler = Banner.
	private func save() {
		guard !working, categoriesLoaded, store.categoriesError == nil else { return }
		if !url.trimmed.isEmpty && !validWebhookURL(url.trimmed) {
			saveError = "Bitte eine gültige Webhook-Adresse angeben."
			return
		}
		let cats = store.categories
			.filter { selectedCategories.contains($0.name) }
			.map(\.name)
		guard !cats.isEmpty else {
			saveError = "Bitte mindestens eine Kategorie auswählen."
			return
		}
		saving = true
		saveError = nil
		savedFlash = false
		testResult = nil
		sendResult = nil
		Task {
			let err = await store.saveNotify(
				frequency: frequency,
				time: time,
				weekday: weekday,
				intervalHours: intervalHours,
				url: url.trimmed,
				token: token.trimmed,
				prompt: prompt,
				categories: cats
			)
			saving = false
			if let err {
				saveError = err
			} else {
				if let notify = store.notify { seed(from: notify) }
				savedFlash = true
				DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
					savedFlash = false
				}
			}
		}
	}

	/// Testversand mit den aktuellen Formularwerten (leere Werte: gespeicherte Config).
	private func sendTest() {
		guard !working, let testTarget else { return }
		if token.trimmed.isEmpty, store.notify?.hasToken != true {
			testResult = NotifyTestResult(ok: false, error: "Bitte zuerst einen Token angeben.")
			return
		}
		testingSend = true
		savedFlash = false
		testResult = nil
		let tk = token.trimmed
		let pr = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
		Task {
			testResult = await store.sendNotifyTest(url: testTarget, token: tk, prompt: pr)
			testingSend = false
		}
	}

	/// „Jetzt senden": echte offene Tasks über die gespeicherte Config verschicken.
	private func sendNow(to target: String) {
		guard canSendNow, savedTarget == target else { return }
		sendingNow = true
		sendResult = nil
		Task {
			sendResult = await store.sendNotifyNow()
			sendingNow = false
		}
	}

	/// Vollständige Webhook-URL am letzten Pfad-Segment in Adresse + Token
	/// aufteilen; nil, wenn sich kein Schlüssel erkennen lässt. Nicht für die
	/// gespeicherte Adresse und nicht, wenn schon ein Schlüssel eingetragen ist.
	private var splitSuggestion: (url: String, token: String)? {
		guard token.isEmpty, url != (store.notify?.url ?? "") else { return nil }
		var s = url.trimmed
		while s.hasSuffix("/") { s.removeLast() }
		guard let slash = s.lastIndex(of: "/"), slash != s.startIndex else { return nil }
		let head = String(s[..<slash])
		let tail = String(s[s.index(after: slash)...])
		guard validWebhookURL(head), !tail.isEmpty else { return nil }
		return (head, tail)
	}

	/// Detailzeile für Ergebnis-Banner: „HTTP 200 · Ergebnis: accepted".
	private static func detail(forStatus status: Int?, outcome: String?,
	                           fallback: String?) -> String? {
		var parts: [String] = []
		if let status { parts.append("HTTP \(status)") }
		if let outcome, !outcome.isEmpty { parts.append("Ergebnis: \(outcome)") }
		if parts.isEmpty { return fallback }
		return parts.joined(separator: " · ")
	}
}

// MARK: – Meldungen auf diesem Mac

/// macOS-Systemmeldungen (lokal, ohne Server): Erinnerung vor Terminen,
/// Tagesplan, überfällige Aufgaben – inkl. Kalender- und Kategoriefilter.
/// Jede Änderung wird sofort gespeichert und wirkt ab dem nächsten Prüftick.
private struct MacNotifySection: View {
	@Environment(AppStore.self) private var store
	/// Beobachtete Einzelstücke (Status + letzter Prüflauf).
	@State private var notifier = Notifier.shared
	@State private var engine = ReminderEngine.shared
	@State private var s = MacNotifyStore.load()
	@State private var busy = false
	@State private var categoriesLoaded = false
	@State private var result: (ok: Bool, text: String, detail: String?)?

	/// Vorlauf-Abstufungen für Terminerinnerungen (Minuten).
	private let leads = [0, 1, 5, 10, 15, 30, 60]

	var body: some View {
		SettingsSectionCard(title: "Meldungen auf diesem Mac") {
			Toggle(isOn: $s.master) {
				Text("Systemmeldungen")
					.font(.callout.weight(.medium))
			}
			.toggleStyle(.switch)
			Text("Erinnerungen erscheinen im Mitteilungszentrum deines Mac – ohne Umweg über den Server. Die App muss laufen, das Fenster darf zu sein.")
				.font(.caption)
				.foregroundStyle(DS.textSecondary)

			permissionRow

			if s.master {
				Divider().overlay(DS.border)

				toggleRow(systemImage: "calendar.badge.clock",
				          title: "Vor Terminen erinnern",
				          hint: "Meldung vor Beginn eines Termins mit Uhrzeit (ganztägige bleiben aus).",
				          isOn: $s.eventsOn)
				if s.eventsOn {
					Picker("Vorlauf", selection: $s.eventLead) {
						ForEach(leads, id: \.self) { minutes in
							Text(Self.leadLabel(minutes)).tag(minutes)
						}
					}
					.frame(maxWidth: 280)
				}

				toggleRow(systemImage: "sunrise",
				          title: "Tagesplan",
				          hint: "Termine und offene Aufgaben des Tages, einmal zu fester Uhrzeit.",
				          isOn: $s.dayPlanOn)
				if s.dayPlanOn {
					timeField("Uhrzeit", text: $s.dayPlanTime)
				}

				toggleRow(systemImage: "exclamationmark.arrow.circlepath",
				          title: "Überfällige Aufgaben",
				          hint: "Erinnerung an Aufgaben mit verpasstem Fälligkeitstag, einmal täglich.",
				          isOn: $s.overdueOn)
				if s.overdueOn {
					timeField("Uhrzeit", text: $s.overdueTime)
				}

				Toggle("Ton abspielen", isOn: $s.sound)
					.font(.callout)

				calendarFilter
				if let error = store.categoriesError {
					ErrorBanner(message: error, retry: { Task { await loadCategories() } })
				} else if !categoriesLoaded {
					SettingsLoading("Kategorien werden geladen …")
				} else {
					filterBlock(
						title: "Nur diese Kategorien",
						hint: "Gilt für Aufgaben. Ohne Auswahl gelten alle Kategorien.",
						available: store.categories.map { ($0.name, $0.name, Color(hex: $0.color)) },
						selection: $s.categories
					)
				}
			}

			if let err = notifier.lastError {
				ErrorBanner(message: err)
			}
			if let res = result {
				ResultBanner(ok: res.ok, title: res.text, detail: res.detail)
			}

			HStack(spacing: DS.Space.sm) {
				Menu("Testen") {
					Button("Test melden") { run(.test) }
					Divider()
					Button("Nächster Termin") { run(.event) }
					Button("Tagesplan") { run(.dayPlan) }
					Button("Überfällige Aufgaben") { run(.overdue) }
				}
				.fixedSize()
				.disabled(busy)

				if busy {
					SettingsLoading("Sende…")
				}

				Spacer(minLength: DS.Space.sm)

				Button("Erinnerungen zurücksetzen") {
					NotifyLog.clearFired()
					result = (true, "Erinnerungen freigegeben.",
					          "Schon gemeldete Termine können heute noch einmal melden.")
				}
				.ghostButton()
				.help("Vergessene Meldungen erlauben schon gemeldete Termine erneut zu senden")
			}

			Text(footer)
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textTertiary)
		}
		.task { await Notifier.shared.refresh() }
		.task { await loadCalendars() }
		.task { await loadCategories() }
		.onChange(of: store.calendars) { _, _ in migrateCalendars() }
		.onChange(of: s) { old, new in
			MacNotifyStore.save(new)
			if !old.master && new.master { Task { await Notifier.shared.ensurePermission() } }
		}
	}

	private func loadCalendars() async {
		await store.loadCalendars()
		migrateCalendars()
	}

	private func migrateCalendars() {
		guard store.calendarsLoaded, store.calendarsError == nil else { return }
		s.migrateCalendars(store.calendars)
	}

	private func loadCategories() async {
		categoriesLoaded = false
		await store.loadCategories()
		categoriesLoaded = store.categoriesError == nil && !Task.isCancelled
	}

	@ViewBuilder
	private var calendarFilter: some View {
		if let error = store.calendarsError {
			ErrorBanner(message: error, retry: { Task { await loadCalendars() } })
		} else if !store.calendarsLoaded {
			SettingsLoading("Kalender werden geladen …")
		} else {
			let available = store.calendars.map { calendar in
				let source = store.connections.first { $0.id == calendar.connectionId }?.name
					?? calendar.connectionName ?? "Unbekannte Quelle"
				return (calendar.id, "\(calendar.name) · \(source)",
				        Color(hex: calendar.colorOverride ?? calendar.color))
			}
			filterBlock(
				title: "Nur diese Kalender",
				hint: "Ohne Auswahl gelten alle Kalender.",
				available: available,
				selection: Binding(get: { Array(s.calendars) }, set: { s.calendars = .init($0) })
			)
		}
	}

	// MARK: Berechtigung

	@ViewBuilder
	private var permissionRow: some View {
		HStack(spacing: DS.Space.sm) {
			Chip(text: permissionText, color: permissionColor, systemImage: "bell.badge")
			if notifier.status == .denied {
				Text("Mac → Einstellungen → Mitteilungen → Horizont erlauben.")
					.font(.caption)
					.foregroundStyle(DS.textSecondary)
			}
			Spacer(minLength: DS.Space.sm)
			if notifier.status == .denied {
				Button("Systemeinstellungen") { Notifier.openSystemSettings() }
					.buttonStyle(.bordered)
			} else if notifier.status != .authorized && notifier.status != .provisional {
				Button("Berechtigung erlauben") {
					Task { await Notifier.shared.requestPermission() }
				}
				.buttonStyle(.bordered)
			}
		}
	}

	private var permissionText: String {
		switch notifier.status {
		case .authorized: return "Meldungen erlaubt"
		case .provisional: return "Meldungen erlaubt (still)"
		case .denied: return "Vom Mac blockiert"
		case .notDetermined: return "Berechtigung offen"
		default: return "Status unbekannt"
		}
	}

	private var permissionColor: Color {
		if notifier.canSend { return DS.success }
		return notifier.status == .denied ? DS.danger : DS.textSecondary
	}

	private var footer: String {
		var parts: [String] = ["Prüft alle \(Int(engine.tickSeconds)) Sekunden"]
		if let at = engine.lastCheck {
			parts.append("zuletzt geprüft \(Fmt.time(Int(at.timeIntervalSince1970 * 1000)))")
		}
		if let last = NotifyLog.lastSent() {
			parts.append("letzte Meldung „\(last.title)“ \(Self.sentFormatter.string(from: last.at))")
		}
		return parts.joined(separator: " · ")
	}

	// MARK: Zeilen

	/// Zeile mit Icon, Titel, Hinweis und Schalter rechts.
	private func toggleRow(systemImage: String, title: String, hint: String,
	                       isOn: Binding<Bool>) -> some View {
		HStack(alignment: .top, spacing: DS.Space.sm) {
			Image(systemName: systemImage)
				.font(.system(size: 12, weight: .medium))
				.foregroundStyle(DS.textTertiary)
				.frame(width: 16)
				.padding(.top, 2)
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
					.font(.callout.weight(.medium))
					.foregroundStyle(DS.textPrimary)
				Text(hint)
					.font(.caption)
					.foregroundStyle(DS.textSecondary)
			}
			Spacer(minLength: DS.Space.md)
			Toggle("", isOn: isOn)
				.labelsHidden()
				.toggleStyle(.switch)
		}
	}

	/// Zeitfeld HH:MM mit Format-Hinweis.
	private func timeField(_ label: String, text: Binding<String>) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(label)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			TextField("HH:MM", text: text)
				.frame(maxWidth: 140)
				.autocorrectionDisabled()
			if !isValidTime(text.wrappedValue) {
				Text("Format: HH:MM (z. B. 07:30)")
					.font(.caption)
					.foregroundStyle(DS.danger)
			}
		}
	}

	/// Chip-Zeile zum Einschränken von Kalendern/Kategorien (leer = alles).
	private func filterBlock(title: String, hint: String,
	                         available: [(id: String, name: String, color: Color)],
	                         selection: Binding<[String]>) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text(title)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			if available.isEmpty {
				Text("Keine Einträge vorhanden.")
					.font(.caption)
					.foregroundStyle(DS.textTertiary)
			} else {
				FlowLayout(spacing: DS.Space.sm) {
					ForEach(available, id: \.id) { item in
						filterChip(item.name, color: item.color,
						           on: selection.wrappedValue.contains(item.id)) {
							if selection.wrappedValue.contains(item.id) {
								selection.wrappedValue.removeAll { $0 == item.id }
							} else {
								selection.wrappedValue.append(item.id)
							}
						}
					}
				}
			}
			if !selection.wrappedValue.isEmpty {
				Button("Auswahl aufheben") { selection.wrappedValue = [] }
					.buttonStyle(.borderless)
			}
			Text(hint)
				.font(.caption)
				.foregroundStyle(DS.textSecondary)
		}
	}

	/// Umschaltbarer Filter-Chip im Chip-Look des Design-Systems.
	private func filterChip(_ name: String, color: Color, on: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			HStack(spacing: DS.Space.xs) {
				if on {
					Image(systemName: "checkmark")
						.font(.system(size: 9, weight: .semibold))
				}
				Text(name).font(DS.Typo.chip)
			}
			.foregroundStyle(on ? color : DS.textSecondary)
			.padding(.horizontal, 7)
			.padding(.vertical, 3)
			.background(Capsule().fill(on ? color.opacity(0.16) : DS.fillSubtle))
			.overlay(Capsule().strokeBorder(on ? color.opacity(0.5) : Color.clear, lineWidth: 1))
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	// MARK: Aktionen

	/// Eine der Meldungen sofort senden (Menü „Testen").
	private func run(_ kind: ReminderEngine.Preview) {
		guard !busy else { return }
		busy = true
		result = nil
		Task {
			let err = await ReminderEngine.shared.sendPreview(kind)
			busy = false
			if let err {
				result = (ok: false, text: "Nichts gesendet.", detail: err)
			} else {
				result = (ok: true, text: "Meldung gesendet – schau oben rechts.", detail: nil)
			}
		}
	}

	private static func leadLabel(_ minutes: Int) -> String {
		switch minutes {
		case 0: return "Genau zum Beginn"
		case 1: return "1 Minute vorher"
		default: return "\(minutes) Minuten vorher"
		}
	}

	private static let sentFormatter: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.dateFormat = "dd.MM. HH:mm"
		return f
	}()
}

// MARK: – Aufgaben-Kategorien

/// Task-Kategorien (Name + Farbe): umbenennen, einfärben, anlegen, löschen.
/// Farbänderungen werden entprellt automatisch gespeichert.
private struct CategoriesSection: View {
	@Environment(AppStore.self) private var store

	let edits: SettingsCategoryEdits
	@State private var loaded = false
	@State private var loading = false

	private var rows: [TaskCategory] { edits.draft ?? store.categories }

	/// Umbenennen-Draft + Fehler pro Kategorie.
	@State private var renameDrafts: [String: String] = [:]
	@State private var rowErrors: [String: String] = [:]

	// Neue Kategorie.
	@State private var newName = ""
	@State private var newColor = Color(nsColor: .systemTeal)
	@State private var addError: String?

	@State private var showResetConfirm = false

	var body: some View {
		SettingsSectionCard(title: "Aufgaben-Kategorien") {
			if let error = store.categoriesError {
				ErrorBanner(message: error, retry: { Task { await loadCategories() } })
			} else if !loaded || loading {
				SettingsLoading("Kategorien werden geladen …")
			}
			if loaded || edits.draft != nil {
				categoryForm
					.disabled(loading || (store.categoriesError != nil && edits.draft == nil))
			}
		}
		.task { await loadCategories() }
		.confirmationDialog(
			"Standard-Kategorien wiederherstellen?",
			isPresented: $showResetConfirm,
			titleVisibility: .visible
		) {
			Button("Standard herstellen") { restoreDefaults() }
		} message: {
			Text("Alle eigenen Kategorien werden durch Hoch, Schule und Niedrig ersetzt.")
		}
	}

	private func loadCategories() async {
		guard !loading else { return }
		loading = true
		defer { loading = false }
		await edits.waitForSave()
		await store.loadCategories()
		loaded = store.categoriesError == nil && !Task.isCancelled
	}

	@ViewBuilder
	private var categoryForm: some View {
		if rows.isEmpty {
			Text("Keine Kategorien vorhanden.").foregroundStyle(.secondary)
		}
		ForEach(rows, id: \.name) { categoryRow($0) }
		Divider()

		HStack(spacing: DS.Space.sm) {
			ColorPicker("Farbe der neuen Kategorie", selection: $newColor)
				.labelsHidden()
			TextField("Neue Kategorie", text: $newName)
				.onSubmit { addCategory() }
			Button("Hinzufügen") { addCategory() }
				.disabled(TaskCategories.normalize(newName) == nil)
		}
		if let error = addError {
			Text(error).font(.caption).foregroundStyle(DS.danger)
		}
		if let error = edits.error {
			ErrorBanner(message: error, retry: { edits.retry(in: store) })
		}
		HStack {
			if edits.saving { SettingsLoading("Wird gespeichert …") }
			Spacer()
			Button("Standard wiederherstellen…") { showResetConfirm = true }
		}
	}

	// MARK: Zeile

	/// Eine Kategorie: Farbe, Name (oder Umbenennen-Formular), Löschen.
	@ViewBuilder
	private func categoryRow(_ cat: TaskCategory) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			HStack(spacing: DS.Space.sm) {
				ColorPicker("", selection: colorBinding(for: cat))
					.labelsHidden()
				if renameDrafts[cat.name] != nil {
					TextField("Neuer Name", text: Binding(
						get: { renameDrafts[cat.name] ?? "" },
						set: { renameDrafts[cat.name] = $0 }
					))
					.frame(maxWidth: 260)
					.onSubmit { commitRename(of: cat) }
					Button("Umbenennen") { commitRename(of: cat) }
						.buttonStyle(.bordered)
					Button("Abbrechen") {
						renameDrafts[cat.name] = nil
						rowErrors[cat.name] = nil
					}
					.buttonStyle(.borderless)
				} else {
					Text(cat.name)
						.font(DS.Typo.rowTitle)
						.foregroundStyle(DS.textPrimary)
					Spacer(minLength: DS.Space.sm)
					Button("Umbenennen") { renameDrafts[cat.name] = cat.name }
						.buttonStyle(.bordered)
					Button {
						deleteCategory(cat)
					} label: {
						Image(systemName: "trash")
					}
					.buttonStyle(.borderless)
					.foregroundStyle(DS.danger)
					.help("Kategorie löschen")
				}
			}
			if let err = rowErrors[cat.name] {
				Text(err).font(.caption).foregroundStyle(DS.danger)
			}
		}
		.padding(DS.Space.sm)
		.background(
			RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
				.fill(DS.fillSubtle)
		)
	}

	// MARK: Aktionen

	/// Farbbindung mit entprelltem Auto-Speichern (~400 ms nach der letzten Änderung).
	private func colorBinding(for cat: TaskCategory) -> Binding<Color> {
		Binding(
			get: {
				guard let row = rows.first(where: { $0.name == cat.name }) else { return .gray }
				return dsColor(hex: row.color) ?? .gray
			},
			set: { newValue in
				guard let i = rows.firstIndex(where: { $0.name == cat.name }) else { return }
				let hex = hexString(from: newValue) ?? rows[i].color
				guard rows[i].color != hex else { return }
				var updated = rows
				updated[i] = TaskCategory(name: cat.name, color: hex)
				edits.save(updated, in: store)
			}
		)
	}

	private func commitRename(of cat: TaskCategory) {
		guard let draft = renameDrafts[cat.name] else { return }
		guard let normalized = TaskCategories.normalize(draft) else {
			rowErrors[cat.name] = "Ungültiger Kategoriename (1–40 Zeichen, ohne Komma/Semikolon)."
			return
		}
		if rows.contains(where: {
			$0.name.lowercased() == normalized.lowercased() && $0.name != cat.name
		}) {
			rowErrors[cat.name] = "Diese Kategorie gibt es schon."
			return
		}
		guard let i = rows.firstIndex(where: { $0.name == cat.name }) else { return }
		var updated = rows
		updated[i] = TaskCategory(name: normalized, color: rows[i].color)
		renameDrafts[cat.name] = nil
		rowErrors[cat.name] = nil
		edits.save(updated, in: store)
	}

	private func addCategory() {
		guard let normalized = TaskCategories.normalize(newName) else {
			addError = "Ungültiger Kategoriename (1–40 Zeichen, ohne Komma/Semikolon)."
			return
		}
		if rows.contains(where: { $0.name.lowercased() == normalized.lowercased() }) {
			addError = "Diese Kategorie gibt es schon."
			return
		}
		guard let hex = hexString(from: newColor) else { return }
		newName = ""
		addError = nil
		edits.save(rows + [TaskCategory(name: normalized, color: hex)], in: store)
	}

	/// Kategorie löschen; bestehende Aufgaben behalten ihren Kategorienamen (ohne Farbe).
	private func deleteCategory(_ cat: TaskCategory) {
		renameDrafts[cat.name] = nil
		rowErrors[cat.name] = nil
		edits.save(rows.filter { $0.name != cat.name }, in: store)
	}

	private func restoreDefaults() {
		renameDrafts = [:]
		rowErrors = [:]
		edits.save(TaskCategories.defaults, in: store)
	}
}

@MainActor
@Observable
private final class SettingsCategoryEdits {
	private(set) var draft: [TaskCategory]?
	private(set) var error: String?
	private var revision = 0
	private var saveTask: Task<Void, Never>?

	var saving: Bool { saveTask != nil }

	func waitForSave() async {
		await saveTask?.value
	}

	func retry(in store: AppStore) {
		if let draft { save(draft, in: store) }
	}

	/// Schreibt Änderungen in der Reihenfolge ihrer Eingabe. Während eines
	/// laufenden Requests genügt danach der zuletzt bearbeitete Stand.
	func save(_ rows: [TaskCategory], in store: AppStore) {
		draft = rows
		error = nil
		revision += 1
		guard saveTask == nil else { return }
		saveTask = Task {
			defer { saveTask = nil }
			while let rows = draft {
				let savingRevision = revision
				let failure = await store.saveCategories(rows)
				guard savingRevision == revision else { continue }
				if let failure {
					error = failure
				} else {
					draft = nil
				}
				return
			}
		}
	}
}

// MARK: – API-Token

@MainActor
@Observable
private final class SettingsTokenVisit {
	var active: UUID?
	var busy = false
	var statusLoaded = false
}

private struct ApiTokenSection: View {
	@Environment(AppStore.self) private var store
	@Environment(AuthStore.self) private var auth
	let visit: SettingsTokenVisit

	@State private var visitID = UUID()
	@State private var loading = false
	private var busy: Bool { visit.busy }
	private var status: ApiTokenView? {
		!loading && !busy && visit.statusLoaded && store.apiTokenError == nil ? store.apiToken : nil
	}
	@State private var actionError: String?
	@State private var showGenerateConfirm = false
	@State private var showRevokeConfirm = false
	@State private var copiedFlash = false

	var body: some View {
		SettingsSectionCard(title: "API-Token") {
			Text("Erlaubt externen Programmen wie dem MCP-Server den Zugriff auf Termine und Aufgaben.")
				.font(.callout)
				.foregroundStyle(.secondary)
			if busy {
				SettingsLoading("API-Zugang wird geändert …")
			} else if loading {
				SettingsLoading("API-Token-Status wird geladen …")
			} else if let error = store.apiTokenError {
				ErrorBanner(message: error, retry: { Task { await loadStatus() } })
			} else if let status {
				Text(status.hasToken ? statusLine(status) : "Noch kein API-Token erstellt.")
					.font(.caption)
					.foregroundStyle(.secondary)
			} else {
				SettingsLoading("API-Token-Status wird geladen …")
			}
			// Klartext gibt es nur einmal — direkt nach dem Erzeugen.
			if visit.active == visitID, let token = store.newApiToken {
				VStack(alignment: .leading, spacing: DS.Space.sm) {
					Text("Neuer Token — wird nur einmal angezeigt, jetzt kopieren:")
						.font(.caption)
						.foregroundStyle(DS.textSecondary)
					HStack(alignment: .top, spacing: DS.Space.sm) {
						Text(token)
							.font(.system(.caption, design: .monospaced))
							.textSelection(.enabled)
							.frame(maxWidth: .infinity, alignment: .leading)
							.padding(DS.Space.sm)
							.background(
								RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
									.fill(DS.fillSubtle)
							)
						VStack(spacing: DS.Space.xs) {
							Button("Kopieren") { copyToken(token) }
								.buttonStyle(.bordered)
							if copiedFlash {
								Text("Kopiert.").font(.caption).foregroundStyle(DS.success)
							}
						}
					}
				}
				.padding(DS.Space.md)
				.background(
					RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
						.fill(DS.success.opacity(0.08))
				)
				.overlay(
					RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
						.strokeBorder(DS.success.opacity(0.3), lineWidth: 1)
				)
			}

			if let err = actionError {
				ErrorBanner(message: err)
			}

			if let status {
				HStack(spacing: DS.Space.sm) {
					if status.hasToken {
						Button("Token ersetzen…") { showGenerateConfirm = true }
						Button("Token widerrufen…", role: .destructive) { showRevokeConfirm = true }
					} else {
						Button("Token erzeugen") { generateToken(replacing: false) }
					}
				}
			}
		}
		.onAppear {
			visit.active = visitID
			if !busy { visit.statusLoaded = false }
			store.newApiToken = nil
		}
		.onDisappear {
			if visit.active == visitID {
				visit.active = nil
				store.newApiToken = nil
			}
		}
		.task { await loadStatus() }
		.confirmationDialog(
			"Den aktuellen Token ersetzen? Er ist danach ungültig.",
			isPresented: $showGenerateConfirm,
			titleVisibility: .visible
		) {
			Button("Token ersetzen", role: .destructive) { generateToken(replacing: true) }
		}
		.confirmationDialog(
			"API-Token widerrufen? Externe Tools verlieren sofort den Zugriff.",
			isPresented: $showRevokeConfirm,
			titleVisibility: .visible
		) {
			Button("Token widerrufen", role: .destructive) { revokeToken() }
		}
	}

	private func loadStatus() async {
		guard !loading, !busy else { return }
		loading = true
		defer { loading = false }
		await store.loadApiToken()
		if visit.active == visitID {
			visit.statusLoaded = store.apiTokenError == nil && !Task.isCancelled
		}
	}

	/// „Token erstellt am 12.03.2026 · zuletzt genutzt 09.05.2026“.
	private func statusLine(_ info: ApiTokenView) -> String {
		var line = "Token erstellt am \(Self.date(info.createdAt) ?? "–")"
		if let last = Self.date(info.lastUsedAt) {
			line += " · zuletzt genutzt \(last)"
		} else {
			line += " · noch nie genutzt"
		}
		return line
	}

	private static func date(_ epochMs: Int?) -> String? {
		guard let epochMs else { return nil }
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.dateStyle = .medium
		return f.string(from: Date(timeIntervalSince1970: Double(epochMs) / 1000))
	}

	private func copyToken(_ token: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(token, forType: .string)
		copiedFlash = true
		Task {
			try? await Task.sleep(for: .seconds(2))
			copiedFlash = false
		}
	}

	private func generateToken(replacing: Bool) {
		guard !busy, status?.hasToken == replacing, let client = auth.client else { return }
		visit.busy = true
		actionError = nil
		Task {
			defer { visit.busy = false }
			do {
				let response = try await client.generateApiToken()
				// Eine verspätete Antwort darf den Schlüssel nach dem Verlassen
				// der Integrationen nicht erneut im AppStore ablegen.
				if visit.active == visitID { store.newApiToken = response.token }
				await store.loadApiToken()
			} catch {
				actionError = error.localizedDescription
				await store.loadApiToken()
			}
			visit.statusLoaded = store.apiTokenError == nil
		}
	}

	private func revokeToken() {
		guard !busy, status?.hasToken == true else { return }
		visit.busy = true
		actionError = nil
		Task {
			defer { visit.busy = false }
			if let error = await store.revokeApiToken() {
				actionError = error
				await store.loadApiToken()
			}
			visit.statusLoaded = store.apiTokenError == nil
		}
	}
}

// MARK: – Hilfsfunktionen

private extension String {
	/// Whitespace am Anfang/Ende entfernt (Kurzform für Formulareingaben).
	var trimmed: String {
		trimmingCharacters(in: .whitespacesAndNewlines)
	}
}

/// Grün/rotes Ergebnis-Banner (Test/Versand) mit optionaler Detailzeile.
private struct ResultBanner: View {
	let ok: Bool
	let title: String
	var detail: String?

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
				.font(.callout.weight(.medium))
			if let detail, !detail.isEmpty {
				Text(detail)
					.font(.caption)
					.textSelection(.enabled)
			}
		}
		.foregroundStyle(ok ? DS.success : DS.danger)
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(DS.Space.sm)
		.background(
			RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
				.fill((ok ? DS.success : DS.danger).opacity(0.10))
		)
		.accessibilityElement(children: .combine)
	}
}

/// Color als Hex-String (#rrggbb) für die Kategorie-Farben; nil wenn nicht konvertierbar.
private func hexString(from color: Color) -> String? {
	guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return nil }
	let r = Int((ns.redComponent * 255).rounded())
	let g = Int((ns.greenComponent * 255).rounded())
	let b = Int((ns.blueComponent * 255).rounded())
	return String(format: "#%02x%02x%02x", r, g, b)
}

/// Prüft das Zeitformat HH:MM (0–23 Uhr, 0–59 Minuten).
private func isValidTime(_ s: String) -> Bool {
	let parts = s.split(separator: ":", omittingEmptySubsequences: false)
	guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
	      let hour = Int(parts[0]), let minute = Int(parts[1]) else { return false }
	return (0...23).contains(hour) && (0...59).contains(minute)
}

/// Hex-Farbe (#RRGGBB oder RRGGBB) als Color, nil bei ungültigem Wert.
private func dsColor(hex: String) -> Color? {
	var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
	if s.hasPrefix("#") { s.removeFirst() }
	guard s.count == 6, let value = UInt64(s, radix: 16) else { return nil }
	return Color(nsColor: NSColor(
		srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
		green: CGFloat((value >> 8) & 0xFF) / 255,
		blue: CGFloat(value & 0xFF) / 255,
		alpha: 1))
}

/// Feste sRGB-Farbe (Design-Vorschau – folgt bewusst nicht der aktuellen Erscheinung).
private func staticRGB(_ hex: UInt64) -> Color {
	Color(nsColor: NSColor(
		srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
		green: CGFloat((hex >> 8) & 0xFF) / 255,
		blue: CGFloat(hex & 0xFF) / 255,
		alpha: 1))
}

/// Einfacher Fluss-Layout für Chip-Listen (Layout-Protokoll, macOS 13+).
private struct FlowLayout: Layout {
	var spacing: CGFloat = DS.Space.sm

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
		let width = proposal.width ?? .infinity
		var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
		for sub in subviews {
			let size = sub.sizeThatFits(.unspecified)
			if x > 0 && x + size.width > width {
				x = 0
				y += rowHeight + spacing
				rowHeight = 0
			}
			x += size.width + spacing
			rowHeight = max(rowHeight, size.height)
		}
		return CGSize(width: width, height: y + rowHeight)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
		var x: CGFloat = bounds.minX, y: CGFloat = bounds.minY, rowHeight: CGFloat = 0
		for sub in subviews {
			let size = sub.sizeThatFits(.unspecified)
			if x > bounds.minX && x + size.width > bounds.maxX {
				x = bounds.minX
				y += rowHeight + spacing
				rowHeight = 0
			}
			sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
			x += size.width + spacing
			rowHeight = max(rowHeight, size.height)
		}
	}
}
