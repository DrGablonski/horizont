#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

struct WebhookSettings: View {
	@Environment(SettingsContext.self) private var context
	@State private var config: NotifyConfigView?
	@State private var notifyError: String?
	@State private var categoryList: [TaskCategory] = []
	@State private var categoriesError: String?

	// Arbeitskopie der Konfiguration (wird aus config initialisiert).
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

	private var hasSavedAddress: Bool { config?.url?.isEmpty == false }
	private var hasAddress: Bool { !url.settingsTrimmed.isEmpty || hasSavedAddress }

	/// Zeitfeld wird nur für tägliche/wöchentliche Läufe benötigt.
	private var showsTime: Bool { frequency == .daily || frequency == .weekly }

	private var working: Bool { saving || testingSend || sendingNow }

	private var savedTarget: String? {
		guard notifyError == nil, !loading,
		      let notify = config, notify.hasToken,
		      let url = notify.url, validWebhookURL(url)
		else { return nil }
		return url
	}

	private var testTarget: String? {
		guard validWebhookURL(url.settingsTrimmed) else { return nil }
		return url.settingsTrimmed
	}

	private var canSendNow: Bool {
		guard !working, seeded, let notify = config, let savedTarget else { return false }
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
		DialogSettingsSection("Aufgaben an andere Dienste senden") {
			Text("Ein Webhook ist eine Internetadresse, an die Horizont deine offenen Aufgaben schickt, zum Beispiel für eine Chat-Nachricht.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
			if let error = notifyError {
				ErrorBanner(message: error, retry: { Task { await loadNotify() } })
			} else if let notify = config, seeded, !loading {
				Group {
					addressField
					if hasAddress {
						tokenField(notify)
						scheduleField
						categoriesField
					}
				}
				.disabled(working)

				if hasAddress { moreOptions(notify) }

				if let err = saveError {
					ErrorBanner(message: err)
				}
				if savedFlash {
					ResultBanner(ok: true, title: "Gespeichert.", detail: nil)
				}
				if hasAddress {
					Button {
						save()
					} label: {
						Text(saving ? "Wird gespeichert …" : "Speichern")
							.padding(.horizontal, DS.Space.lg)
					}
					.disabled(working || !categoriesLoaded || categoriesError != nil)
					.primaryButton()
					.fixedSize()
				}
			} else {
				ProgressView("Webhook wird geladen …")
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
		do {
			config = try await context.client.notifyConfig()
			notifyError = nil
		} catch { notifyError = error.localizedDescription }
		if let notify = config, notifyError == nil, !seeded {
			seed(from: notify)
		}
	}

	private func loadCategories() async {
		categoriesLoaded = false
		do {
			categoryList = try await context.client.categories()
			categoriesError = nil
		} catch { categoriesError = error.localizedDescription }
		categoriesLoaded = categoriesError == nil && !Task.isCancelled
	}

	// MARK: Formularfelder

	private var addressField: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			settingsField("Webhook-Adresse", text: $url, placeholder: "https://…")
			if let parts = splitSuggestion {
				Button("Token aus der Adresse übernehmen") {
					url = parts.url
					token = parts.token
				}
				.ghostButton()
			}
			// Der Server behält bei leerer Eingabe die gespeicherte Adresse.
			if url.settingsTrimmed.isEmpty && hasSavedAddress {
				Text("Ohne Eingabe bleibt die gespeicherte Adresse erhalten. Zum Abschalten wähle unten „Aus“.")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}
		}
	}

	private func tokenField(_ notify: NotifyConfigView) -> some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			settingsField("Token", text: $token, secure: true,
			              placeholder: notify.hasToken
			                  ? "Gespeichert. Leer lassen, um ihn zu behalten."
			                  : "Letzter Teil der Webhook-Adresse")
			Text("Ein Token ist ein geheimer Zugriffsschlüssel. Du bekommst ihn zusammen mit der Adresse.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
	}

	/// Nachrichtentext, Test und sofortiger Versand.
	private func moreOptions(_ notify: NotifyConfigView) -> some View {
		DisclosureGroup("Weitere Optionen") {
			messageField.disabled(working)

			VStack(alignment: .leading, spacing: DS.Space.sm) {
				Button(testingSend ? "Wird getestet …" : "Testnachricht senden") { sendTest() }
					.ghostButton()
					.disabled(working || testTarget == nil ||
					          (token.settingsTrimmed.isEmpty && !notify.hasToken))
				Button(sendingNow ? "Wird gesendet …" : "Offene Aufgaben jetzt senden …") {
					showSendConfirm = true
				}
				.ghostButton()
				.disabled(!canSendNow)
			}
			if !canSendNow && !working {
				Text("Offene Aufgaben kannst du senden, sobald Adresse, Token und alle Änderungen gespeichert sind.")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)
			}

			if let res = testResult {
				ResultBanner(
					ok: res.ok,
					title: res.ok ? "Testnachricht angenommen." : "Test fehlgeschlagen.",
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
				Text("Letzter Versand: \(run.date) · \(run.status)")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textTertiary)
			}
		}
	}

	private var messageField: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text("Text der Nachricht")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			TextField("Text der Nachricht", text: $prompt,
			          prompt: dsPrompt("z. B. Deine offenen Aufgaben (Stand {{stand}}): {{body}}"),
			          axis: .vertical)
				.accessibilityLabel("Text der Nachricht")
				.lineLimit(3, reservesSpace: true)
				.autocorrectionDisabled()
				.dsField()
			Text("{{body}} wird durch deine Aufgaben ersetzt, {{stand}} durch Datum, Uhrzeit und Anzahl.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
	}

	private var categoriesField: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text("Aufgaben aus diesen Kategorien (leer: alle)")
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			if let error = categoriesError {
				ErrorBanner(message: error, retry: { Task { await loadCategories() } })
			} else if !categoriesLoaded {
				ProgressView("Kategorien werden geladen …")
			} else if categoryList.isEmpty {
				Text("Keine Kategorien vorhanden.").foregroundStyle(.secondary)
			} else {
				SettingsFlowLayout(horizontalSpacing: DS.Space.sm, verticalSpacing: DS.Space.xs) {
					ForEach(categoryList, id: \.name) { cat in
						let on = selectedCategories.contains(cat.name)
						Button {
							if on { selectedCategories.remove(cat.name) } else { selectedCategories.insert(cat.name) }
						} label: {
							Label(cat.name, systemImage: on ? "checkmark.circle.fill" : "circle")
						}
						.ghostButton()
						.accessibilityAddTraits(on ? .isSelected : [])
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
			.pickerStyle(.menu)

			if showsTime {
				DatePicker("Sendezeit", selection: $time.timeOfDay,
				           displayedComponents: .hourAndMinute)
					.environment(\.locale, Fmt.german)
			}

			if frequency == .weekly {
				Picker("Wochentag", selection: $weekday) {
					ForEach(0..<7, id: \.self) { idx in
						Text(weekdayNames[idx]).tag(idx)
					}
				}
				.fixedSize()
			}

			if frequency == .interval {
				Stepper(intervalHours == 1 ? "Jede Stunde" : "Alle \(intervalHours) Stunden", value: $intervalHours, in: 1...23)
			}
		}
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

	/// Speichert die aktuelle Konfiguration und übernimmt die Antwort des Servers.
	private func save() {
		guard !working, categoriesLoaded, categoriesError == nil else { return }
		if !url.settingsTrimmed.isEmpty && !validWebhookURL(url.settingsTrimmed) {
			saveError = "Bitte eine gültige Webhook-Adresse angeben."
			return
		}
		let cats = categoryList
			.filter { selectedCategories.contains($0.name) }
			.map(\.name)
		saving = true
		saveError = nil
		savedFlash = false
		testResult = nil
		sendResult = nil
		Task {
			defer { saving = false }
			do {
				let updated = try await context.client.saveNotifyConfig([
					"frequency": frequency.rawValue, "time": time, "weekday": weekday,
					"intervalHours": intervalHours, "url": url.settingsTrimmed,
					"token": token.settingsTrimmed, "prompt": prompt, "categories": cats,
				])
				config = updated
				seed(from: updated)
				savedFlash = true
			} catch {
				saveError = error.localizedDescription
			}
		}
	}

	/// Testversand mit den aktuellen Formularwerten (leere Werte: gespeicherte Config).
	private func sendTest() {
		guard !working, let testTarget else { return }
		if token.settingsTrimmed.isEmpty, config?.hasToken != true {
			testResult = NotifyTestResult(ok: false, error: "Bitte zuerst einen Token angeben.")
			return
		}
		testingSend = true
		savedFlash = false
		testResult = nil
		let tk = token.settingsTrimmed
		let pr = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
		Task {
			do {
				testResult = try await context.client.sendNotifyTest(url: testTarget, token: tk, prompt: pr)
			} catch { testResult = NotifyTestResult(ok: false, error: error.localizedDescription) }
			testingSend = false
		}
	}

	/// „Jetzt senden": echte offene Tasks über die gespeicherte Config verschicken.
	private func sendNow(to target: String) {
		guard canSendNow, savedTarget == target else { return }
		sendingNow = true
		sendResult = nil
		Task {
			do {
				sendResult = try await context.client.sendNotifyNow()
			} catch { sendResult = NotifySendResult(ok: false, error: error.localizedDescription) }
			sendingNow = false
		}
	}

	/// Vollständige Webhook-URL am letzten Pfad-Segment in Adresse + Token
	/// aufteilen; nil, wenn sich kein Schlüssel erkennen lässt. Nicht für die
	/// gespeicherte Adresse und nicht, wenn schon ein Schlüssel eingetragen ist.
	private var splitSuggestion: (url: String, token: String)? {
		guard token.isEmpty, url != (config?.url ?? "") else { return nil }
		var s = url.settingsTrimmed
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


private func settingsField(_ label: String, text: Binding<String>, secure: Bool = false,
                           placeholder: String) -> some View {
	DialogField(label) {
		Group {
			if secure {
				SecureField(label, text: text, prompt: dsPrompt(placeholder))
			} else {
				TextField(label, text: text, prompt: dsPrompt(placeholder))
					.keyboardType(.URL)
			}
		}
		.accessibilityLabel(label)
		.textInputAutocapitalization(.never)
		.autocorrectionDisabled()
		.dsField()
	}
}

extension String {
	/// „HH:MM“ als Uhrzeit von heute, für `DatePicker`.
	var timeOfDay: Date {
		get {
			let parts = split(separator: ":").compactMap { Int($0) }
			guard parts.count == 2 else { return .now }
			return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
		}
		set {
			let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
			self = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
		}
	}
}
#endif
