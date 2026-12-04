import HorizontKit
import PhotosUI
import SwiftUI

/// Dialog „Fehler melden“ als Blatt: kurz beschreiben, was kaputt ist, optional
/// einen Screenshot anhängen — der Server daraus ein Forgejo-Issue (Label „bug“)
/// mit Anhang. Version, Gerät und Zeitstempel werden automatisch angehängt.
/// Nach Erfolg zeigt das Blatt die Issue-Nummer mit Link zum Öffnen.
struct FeedbackView: View {
	@Environment(AppStore.self) private var store
	@Environment(\.dismiss) private var dismiss

	@State private var text = ""
	@State private var pickerItem: PhotosPickerItem?
	@State private var imageData: Data?
	@State private var sending = false
	@State private var error: String?
	@State private var result: FeedbackClient.Issue?

	private var trimmed: String {
		text.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	private var canSend: Bool { !trimmed.isEmpty && !sending }

	var body: some View {
		NavigationStack {
			Group {
				if let result {
					successView(result)
				} else {
					inputView
				}
			}
			.navigationTitle(result == nil ? "Fehler melden" : "Gemeldet")
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					if result == nil {
						Button("Abbrechen") { dismiss() }
					}
				}
			}
		}
		.presentationDetents([.medium, .large])
	}

	// MARK: – Eingabe

	private var inputView: some View {
		Form {
			Section {
				ZStack(alignment: .topLeading) {
					TextEditor(text: $text)
						.frame(minHeight: 120)
						.accessibilityIdentifier("feedback.text")
					if text.isEmpty {
						Text("Was ist passiert? Die erste Zeile wird der Issue-Titel …")
							.foregroundStyle(DS.textTertiary)
							.padding(.top, 8)
							.padding(.leading, 5)
							.allowsHitTesting(false)
					}
				}
			} footer: {
				Text("App-Version, Gerät und Zeit werden automatisch mitgeschickt.")
			}

			Section("Screenshot (optional)") {
				if let imageData, let image = UIImage(data: imageData) {
					HStack(spacing: DS.Space.md) {
						Image(uiImage: image)
							.resizable()
							.scaledToFill()
							.frame(width: 64, height: 64)
							.clipShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
						Spacer()
						Button("Entfernen", role: .destructive) {
							self.imageData = nil
							pickerItem = nil
						}
					}
				} else {
					PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
						Label("Foto auswählen", systemImage: "photo.on.rectangle.angled")
					}
				}
			}

			if let error {
				Section {
					ErrorBanner(message: error)
				}
			}
		}
		.safeAreaInset(edge: .bottom) {
			Button {
				send()
			} label: {
				HStack {
					if sending {
						ProgressView().tint(.white)
					}
					Text(sending ? "Wird gesendet …" : "Senden")
						.fontWeight(.semibold)
				}
				.frame(maxWidth: .infinity)
			}
			.buttonStyle(.borderedProminent)
			.controlSize(.large)
			.disabled(!canSend)
			.accessibilityIdentifier("feedback.send")
			.padding([.horizontal, .bottom], DS.Space.lg)
			.background(DS.card.ignoresSafeArea(edges: .bottom))
		}
		.onChange(of: pickerItem) { _, item in
			guard let item else { return }
			Task {
				guard
					let data = try? await item.loadTransferable(type: Data.self),
					let image = UIImage(data: data),
					let jpeg = compressedJpeg(of: image)
				else { return }
				imageData = jpeg
			}
		}
	}

	/// JPEG mit begrenzter Größe: iPhone-Screenshots werden bei Qualität 0.8
	/// klein genug für den 12-MiB-Endpunkt; zur Not nochmals komprimieren.
	private func compressedJpeg(of image: UIImage) -> Data? {
		guard var data = image.jpegData(compressionQuality: 0.8) else { return nil }
		if data.count > 10_000_000 {
			data = image.jpegData(compressionQuality: 0.5) ?? data
		}
		return data
	}

	// MARK: – Erfolg

	private func successView(_ result: FeedbackClient.Issue) -> some View {
		VStack(spacing: DS.Space.lg) {
			Spacer()
			Image(systemName: "checkmark.seal.fill")
				.font(.system(size: 56))
				.foregroundStyle(DS.success)
			Text("Danke für die Meldung!")
				.font(.title3.weight(.semibold))
				.foregroundStyle(DS.textPrimary)
			Text("Issue #\(result.index) wurde angelegt.")
				.font(.callout)
				.foregroundStyle(DS.textSecondary)
			Link("Issue öffnen", destination: URL(string: result.url) ?? URL(string: "about:blank")!)
				.font(.callout.weight(.medium))
			Spacer()
			Button("Fertig") { dismiss() }
				.buttonStyle(.borderedProminent)
				.controlSize(.large)
			Spacer().frame(height: DS.Space.lg)
		}
		.frame(maxWidth: .infinity)
	}

	// MARK: – Senden

	private func send() {
		guard canSend else { return }
		sending = true
		error = nil
		let serverURL = store.client.baseURL
		let context = Self.reportContext(server: serverURL.absoluteString)
		let screenshot = imageData
		Task {
			do {
				// Über den Horizont-Server: nur er kennt den Forgejo-Schlüssel.
				result = try await FeedbackClient.submit(serverURL: serverURL, text: trimmed,
				                                         context: context, screenshot: screenshot)
			} catch {
				self.error = error.localizedDescription
			}
			sending = false
		}
	}

	/// Metadaten für den Issue-Fuß: App, Version, iOS, Gerät, Server, Zeit.
	static func reportContext(server: String) -> [String: String] {
		let info = Bundle.main.infoDictionary
		let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
		let build = info?["CFBundleVersion"] as? String ?? "1"
		return [
			"app": "Horizont (iPhone)",
			"version": "\(short) (\(build))",
			"os": "iOS \(UIDevice.current.systemVersion)",
			"device": deviceIdentifier(),
			"server": server,
			"time": ISO8601DateFormatter().string(from: Date())
		]
	}

	/// Modell-Kennung (z. B. „iPhone16,2“) aus utsname.machine.
	private static func deviceIdentifier() -> String {
		var systemInfo = utsname()
		uname(&systemInfo)
		return Mirror(reflecting: systemInfo.machine).children.reduce(into: "") { part, child in
			guard let value = child.value as? Int8, value != 0 else { return }
			part.append(Character(UnicodeScalar(UInt8(value))))
		}
	}
}
