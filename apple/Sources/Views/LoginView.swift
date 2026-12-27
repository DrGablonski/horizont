import HorizontKit
import SwiftUI

/// Anmelde-Maske: Marke, darunter Server-, Benutzer- und Passwortfeld.
struct LoginView: View {
	@Environment(AuthStore.self) private var auth

	@State private var server: String = ""
	@State private var username: String = ""
	@State private var password: String = ""
	@State private var busy = false
	@State private var errorText: String?
	@FocusState private var focusedField: Field?

	private enum Field {
		case server, user, password
	}

	private let serverHint =
		"Adresse mit http:// oder https://. Ohne Angabe wird HTTPS verwendet. Im Heimnetz ist es meist http://."

	private var canSubmit: Bool {
		!busy && !server.isEmpty && !username.isEmpty && !password.isEmpty
	}

	var body: some View {
		ZStack {
			DS.background

			VStack(spacing: 0) {
				ScrollView {
					VStack(spacing: DS.Space.xl) {
						header

						VStack(spacing: DS.Space.md) {
							FieldRow(title: "Server") {
								TextField("Server-URL", text: $server,
								          prompt: dsPrompt("http://server.example:3001"))
									.autocorrectionDisabled()
									.dsField()
									.focused($focusedField, equals: .server)
									.accessibilityIdentifier("login.server")
									.accessibilityHint(serverHint)
									.onSubmit { focusedField = .user }
							}
							Text(serverHint)
								.font(DS.Typo.meta)
								.foregroundStyle(DS.textSecondary)
								.fixedSize(horizontal: false, vertical: true)
								.frame(maxWidth: .infinity, alignment: .leading)
							FieldRow(title: "Benutzername") {
								TextField("Benutzername", text: $username,
								          prompt: dsPrompt("Benutzername"))
									.autocorrectionDisabled()
									.dsField()
									.focused($focusedField, equals: .user)
									.accessibilityIdentifier("login.username")
									.onSubmit { focusedField = .password }
							}
							FieldRow(title: "Passwort") {
								SecureField("Passwort", text: $password,
								           prompt: dsPrompt("Passwort"))
									.dsField()
									.focused($focusedField, equals: .password)
									.accessibilityIdentifier("login.password")
									.onSubmit { submit() }
							}
						}

						if let errorText {
							ErrorBanner(message: errorText)
						}

						Button {
							submit()
						} label: {
							if busy {
								ProgressView()
									.controlSize(.regular)
									.tint(DS.onAccent)
									.frame(maxWidth: .infinity, minHeight: 20)
							} else {
								Text("Anmelden")
							}
						}
						.primaryButton()
						.accessibilityIdentifier("login.submit")
						.disabled(!canSubmit)
					}
					.padding(DS.Space.xxl)
					.padding(.top, DS.Space.lg)
					.frame(maxWidth: 380)
					.padding(.vertical, DS.Space.xl)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				// Berührt die Scrollfläche die Titelleiste, zeichnet macOS dort einen
				// hellen Streifen in der Breite des Formulars.
				.padding(.top, 1)

				footnote
					.padding(.bottom, DS.Space.lg)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear {
			server = auth.serverURL
			username = auth.lastUsername
		}
	}

	// MARK: – Teilstücke

	private var header: some View {
		VStack(spacing: DS.Space.sm) {
			BrandTile(size: 60)
				.padding(.bottom, DS.Space.sm)
			Text("Horizont")
				.font(DS.Typo.display)
				.tracking(-1.2)
				.foregroundStyle(DS.textPrimary)
			Text("Vergangenheit, Jetzt, Zukunft")
				.font(DS.Typo.displayAccent)
				.foregroundStyle(DS.accent)
				.lineLimit(1)
				.minimumScaleFactor(0.7)
		}
	}

	private var footnote: some View {
		Text("Dein Kalender auf deinem eigenen Server")
			.font(DS.Typo.chip)
			.foregroundStyle(DS.textTertiary)
			.accessibilityHidden(true)
	}

	// MARK: – Aktionen

	private func submit() {
		guard canSubmit else { return }
		focusedField = nil
		busy = true
		errorText = nil
		Task {
			do {
				try await auth.login(server: server, username: username, password: password)
			} catch {
				var message = error.localizedDescription
				if case APIError.network = error, !server.contains("://") {
					message += " Tipp: Läuft der Server ohne TLS, http:// vor die Adresse setzen."
				}
				errorText = message
			}
			busy = false
		}
	}
}

/// Eingabefeld mit Beschriftung darüber.
private struct FieldRow<Content: View>: View {
	let title: String
	@ViewBuilder var content: Content

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(title)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			content
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
