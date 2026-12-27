#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit

struct ApiTokenSettings: View {
	@Environment(SettingsContext.self) private var context
	@State private var status: ApiTokenView?
	@State private var newToken: String?
	@State private var error: String?
	@State private var busy = true
	@State private var confirmReplace = false
	@State private var confirmRevoke = false
	@State private var copied = false

	var body: some View {
		DialogSettingsSection("Zugriff für andere Programme") {
			Text("Mit einem API-Token können andere Programme deine Termine und Aufgaben lesen und ändern, zum Beispiel ein KI-Assistent über den MCP-Server von Horizont.")
				.foregroundStyle(DS.textSecondary)

			if busy { ProgressView("API-Token-Status wird geladen …") }
			if let error { ErrorBanner(message: error, retry: { Task { await loadStatus() } }) }
			if let status {
				if let date = status.createdAt, status.hasToken {
					Text("Erstellt: \(Date(timeIntervalSince1970: Double(date) / 1000).formatted(date: .abbreviated, time: .omitted))")
				} else if !status.hasToken {
					Text("Noch kein API-Token erstellt.")
				}
				if let lastUsed = status.lastUsedAt {
					Text("Zuletzt genutzt: \(Date(timeIntervalSince1970: Double(lastUsed) / 1000).formatted(date: .abbreviated, time: .omitted))")
				}
				if status.hasToken {
					Button("Token ersetzen …") { confirmReplace = true }.ghostButton()
					Button("Token widerrufen …", role: .destructive) { confirmRevoke = true }.ghostButton()
				} else {
					Button("Token erzeugen") { changeToken() }.ghostButton()
				}
			}
			if let newToken {
				Text("Kopiere den neuen Token jetzt. Er wird nur einmal angezeigt.")
					.font(DS.Typo.meta)
				Text(newToken)
					.font(.system(.body, design: .monospaced))
					.textSelection(.enabled)
					.padding(DS.Space.sm)
					.background(DS.fillSubtle)
				Button(copied ? "Kopiert" : "Kopieren") {
					UIPasteboard.general.setItems([["public.utf8-plain-text": newToken]],
					                              options: [.localOnly: true])
					copied = true
				}
				.ghostButton()
			}
		}
		.disabled(busy)
		.task { await loadStatus() }
		.onAppear { visit = UUID() }
		.onDisappear {
			visit = nil
			newToken = nil
		}
		.alert("API-Token ersetzen?", isPresented: $confirmReplace) {
			Button("Abbrechen", role: .cancel) {}
			Button("Token ersetzen", role: .destructive) { changeToken() }
		} message: {
			Text("Der aktuelle Token wird ungültig.")
		}
		.alert("API-Token widerrufen?", isPresented: $confirmRevoke) {
			Button("Abbrechen", role: .cancel) {}
			Button("Token widerrufen", role: .destructive) { changeToken(revoke: true) }
		} message: {
			Text("Externe Programme verlieren sofort den Zugriff.")
		}
	}

	private func loadStatus() async {
		busy = true
		defer { busy = false }
		do {
			status = try await context.client.apiToken()
			error = nil
		} catch {
			self.error = error.localizedDescription
		}
	}

	@State private var visit: UUID?

	private func changeToken(revoke: Bool = false) {
		guard !busy, let currentVisit = visit else { return }
		busy = true
		newToken = nil
		copied = false
		error = nil
		Task {
			do {
				let token = try await performChange(revoke: revoke)
				if visit == currentVisit { newToken = token }
				await loadStatus()
			} catch {
				self.error = error.localizedDescription
				busy = false
			}
		}
	}

	private func performChange(revoke: Bool) async throws -> String? {
		if revoke {
			try await context.client.revokeApiToken()
			return nil
		}
		return try await context.client.generateApiToken().token
	}
}
#endif
