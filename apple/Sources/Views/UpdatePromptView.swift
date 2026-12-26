import AppKit
import HorizontKit
import SwiftUI

/// Dialog für den Update-Hinweis: zeigt die Release-Notes und installiert nach
/// Bestätigung selbst oder verlinkt die Release-Seite, wenn der App-Ordner
/// nicht schreibbar ist oder die Installation/Signaturprüfung scheitert.
struct UpdatePromptView: View {
	@Environment(MacUpdater.self) private var updater

	var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.md) {
			switch updater.phase {
			case .available(let release):
				availableView(release)
			case .downloading:
				ProgressView("Wird geladen …")
					.frame(maxWidth: .infinity)
			case .installing:
				ProgressView("Wird installiert …")
					.frame(maxWidth: .infinity)
			case .failed(let message):
				Text(message)
					.font(DS.Typo.rowTitle)
					.foregroundStyle(DS.danger)
				HStack {
					Spacer()
					Button("Schließen") { updater.showPrompt = false }
						.keyboardShortcut(.defaultAction)
						.updateButton()
				}
			case .manual(let release, let message):
				Text("Manuell installieren")
					.font(DS.Typo.cardTitle)
				Text(message)
					.font(DS.Typo.rowTitle)
					.fixedSize(horizontal: false, vertical: true)
				HStack(spacing: DS.Space.sm) {
					Button("Schließen") { updater.showPrompt = false }
						.ghostButton()
						.keyboardShortcut(.cancelAction)
					Spacer()
					Button("Release-Seite öffnen") {
						NSWorkspace.shared.open(release.pageURL)
						updater.showPrompt = false
					}
					.keyboardShortcut(.defaultAction)
					.updateButton()
				}
			case .idle, .checking, .upToDate:
				// Kann bei offenem Sheet nicht auftreten (Phase ist dort
				// immer available/downloading/installing/failed/manual).
				EmptyView()
			}
		}
		.padding(DS.Space.xl)
		.frame(width: 460)
		.background(DS.card)
	}

	@ViewBuilder
	private func availableView(_ release: UpdateRelease) -> some View {
		Text("Update verfügbar")
			.font(DS.Typo.cardTitle)
		Text(release.title)
			.font(DS.Typo.rowTitle)
		Text("Installiert: \(appVersion)")
			.font(DS.Typo.meta)
			.foregroundStyle(DS.textSecondary)

		ScrollView {
			Text(release.notes)
				.font(DS.Typo.rowTitle)
				.frame(maxWidth: .infinity, alignment: .leading)
				.textSelection(.enabled)
				.padding(DS.Space.md)
		}
		.frame(maxHeight: 180)
		.background(
			RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
				.fill(DS.fillSubtle)
		)
		// Der Laufbalken bleibt innerhalb der runden Ecken.
		.clipShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))

		HStack(spacing: DS.Space.sm) {
			Button("Später") { updater.showPrompt = false }
				.ghostButton()
				.keyboardShortcut(.cancelAction)
			Button("Version überspringen") { updater.skip(release) }
				.ghostButton()
			Spacer()
			if updater.canInstall {
				Button("Installieren und neu starten") {
					Task { await updater.install(release) }
				}
				.keyboardShortcut(.defaultAction)
				.updateButton()
			} else {
				Button("Release-Seite öffnen") {
					NSWorkspace.shared.open(release.pageURL)
				}
				.keyboardShortcut(.defaultAction)
				.updateButton()
			}
		}
		if !updater.canInstall {
			Text("Horizont liegt in einem schreibgeschützten Ordner. Bitte die App nach /Programme verschieben.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
	}

	/// Eigene Version mit Build-Nummer, wie in den Einstellungen.
	private var appVersion: String {
		let info = Bundle.main.infoDictionary
		let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
		let build = info?["CFBundleVersion"] as? String ?? "1"
		return "\(short) (\(build))"
	}
}

private extension View {
	/// Hauptknopf rechts unten, so breit wie sein Text.
	func updateButton() -> some View { primaryButton().fixedSize() }
}
