#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI

public struct HorizontLogin<Brand: View>: View {
	private let initialServer: String
	private let initialUsername: String
	private let login: (String, String, String) async throws -> Void
	private let brand: Brand

	public init(server: String, username: String,
	            login: @escaping (String, String, String) async throws -> Void,
	            @ViewBuilder brand: () -> Brand) {
		initialServer = server
		initialUsername = username
		self.login = login
		self.brand = brand()
	}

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
		"Adresse mit http:// oder https://. Ohne Angabe wird HTTPS verwendet – im Heimnetz meist http://."

	private var canSubmit: Bool {
		!busy && !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !username.isEmpty && !password.isEmpty
	}

	public var body: some View {
		ZStack {
			DS.background.ignoresSafeArea()

			VStack(spacing: 0) {
				ScrollView {
					VStack(spacing: DS.Space.xl) {
						header

						VStack(spacing: DS.Space.md) {
							FieldRow(title: "Server", focused: focusedField == .server) {
								TextField("Server-URL", text: $server,
								          prompt: dsPrompt("http://server.example:3001"))
									.accessibilityLabel("Server-URL")
									.autocorrectionDisabled()
									.keyboardType(.URL)
									.textInputAutocapitalization(.never)
									.focused($focusedField, equals: .server)
									.accessibilityIdentifier("login.server")
									.accessibilityHint(serverHint)
									.submitLabel(.next)
									.onSubmit { focusedField = .user }
							}
							Text(serverHint)
								.font(DS.Typo.meta)
								.foregroundStyle(DS.textSecondary)
								.fixedSize(horizontal: false, vertical: true)
								.frame(maxWidth: .infinity, alignment: .leading)
							FieldRow(title: "Benutzername", focused: focusedField == .user) {
								TextField("Benutzername", text: $username,
								          prompt: dsPrompt("Benutzername"))
									.accessibilityLabel("Benutzername")
									.autocorrectionDisabled()
									.textInputAutocapitalization(.never)
									.focused($focusedField, equals: .user)
									.accessibilityIdentifier("login.username")
									.textContentType(.username)
									.submitLabel(.next)
									.onSubmit { focusedField = .password }
							}
							FieldRow(title: "Passwort", focused: focusedField == .password) {
								SecureField("Passwort", text: $password,
								           prompt: dsPrompt("Passwort"))
									.accessibilityLabel("Passwort")
									.focused($focusedField, equals: .password)
									.accessibilityIdentifier("login.password")
									.textContentType(.password)
									.submitLabel(.go)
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
						.frame(maxWidth: .infinity)
						.accessibilityIdentifier("login.submit")
						.disabled(!canSubmit)

						// Mitscrollend: Am unteren Rand festgesetzt läge sie bei
						// Tastatur oder großer Schrift über den Feldern.
						footnote
					}
					.padding(.horizontal, DS.Space.xl)
					.frame(maxWidth: 380)
					.padding(.vertical, DS.Space.xl)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.scrollDismissesKeyboard(.interactively)
				// Tastatur-Leiste: „Anmelden“ ist auch erreichbar, wenn die
				// Tastatur den großen Button auf kleinen Displays verdeckt.
				.toolbar {
					ToolbarItemGroup(placement: .keyboard) {
						Spacer()
						Button("Fertig") { focusedField = nil }
						Spacer()
						Button("Anmelden") { submit() }
							.font(.callout.weight(.semibold))
							.disabled(!canSubmit)
					}
				}
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear {
			server = initialServer
			username = initialUsername
		}
	}

	// MARK: – Teilstücke

	private var header: some View {
		VStack(spacing: DS.Space.sm) {
			brand
				.padding(.bottom, DS.Space.sm)
			Text("Horizont")
				.font(DS.Typo.display)
				.foregroundStyle(DS.textPrimary)
			Text("Vergangenheit, Jetzt, Zukunft")
				.font(DS.Typo.displayAccent)
				.foregroundStyle(DS.accent)
				.multilineTextAlignment(.center)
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
		guard !busy else { return }
		let s = server.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !s.isEmpty, !username.isEmpty, !password.isEmpty else {
			errorText = "Bitte Server-URL, Benutzername und Passwort ausfüllen."
			return
		}
		focusedField = nil
		busy = true
		errorText = nil
		Task {
			do {
				try await login(s, username, password)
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

/// Beschriftetes Eingabefeld mit sichtbarem Fokus.
private struct FieldRow<Content: View>: View {
	let title: String
	var focused: Bool = false
	@ViewBuilder var content: () -> Content

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.xs) {
			Text(title)
				.font(DS.Typo.metaStrong)
				.foregroundStyle(DS.textSecondary)
			content()
				.dsField()
				.frame(minHeight: DS.touchTarget)
				.overlay {
					RoundedRectangle(cornerRadius: DS.Radius.md)
						.strokeBorder(focused ? DS.accent : .clear)
						.allowsHitTesting(false)
				}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
#endif
