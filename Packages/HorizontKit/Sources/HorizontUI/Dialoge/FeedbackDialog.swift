#if canImport(UIKit) && os(iOS)
import HorizontKit
import PhotosUI
import SwiftUI

public struct FeedbackDialog: View {
	private let serverURL: URL

	public init(serverURL: URL) { self.serverURL = serverURL }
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

	@State private var loadingImage = false

	private var canSend: Bool { !trimmed.isEmpty && !sending && !loadingImage }

	public var body: some View {
		if let result {
			successView(result)
		} else {
			DialogEditor(title: "Fehler melden", saveTitle: "Senden",
			             saveIdentifier: "feedback.send", saving: sending, canSave: canSend,
			             hasChanges: !trimmed.isEmpty || imageData != nil, error: error, save: send) {
				DialogField("Beschreibung") {
					ZStack(alignment: .topLeading) {
						TextEditor(text: $text)
							.accessibilityLabel("Beschreibung")
							.accessibilityIdentifier("feedback.text")
							.frame(minHeight: 110)
							.dsField()
						if text.isEmpty {
							Text("Was ist passiert?")
								.foregroundStyle(DS.textTertiary)
								.padding(.horizontal, DS.Space.lg)
								.padding(.vertical, DS.Space.lg)
								.allowsHitTesting(false)
								.accessibilityHidden(true)
						}
					}
				}
				Text("App-Version, Gerät und Zeit werden automatisch mitgeschickt.")
					.font(DS.Typo.meta)
					.foregroundStyle(DS.textSecondary)

				DialogField("Screenshot (optional)") {
					if let imageData, let image = UIImage(data: imageData) {
						HStack {
							Image(uiImage: image)
								.resizable()
								.scaledToFit()
								.frame(maxWidth: 80, maxHeight: 80)
								.clipShape(RoundedRectangle(cornerRadius: DS.Radius.md))
								.accessibilityLabel("Angehängter Screenshot")
							Button("Entfernen", role: .destructive) {
								self.imageData = nil
								pickerItem = nil
							}
							.ghostButton()
						}
					} else if loadingImage {
						ProgressView("Screenshot wird geladen …")
					} else {
						PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
							Label("Foto auswählen", systemImage: "photo.on.rectangle.angled")
								.frame(minHeight: DS.touchTarget)
						}
					}
				}
			}
			.task(id: pickerItem) {
				guard let item = pickerItem else { return }
				loadingImage = true
				error = nil
				defer { if pickerItem == item { loadingImage = false } }
				guard let data = try? await item.loadTransferable(type: Data.self),
				      let image = UIImage(data: data), let jpeg = compressedJpeg(of: image),
				      jpeg.count <= 10_000_000 else {
					if !Task.isCancelled {
						loadingImage = false
						pickerItem = nil
						error = "Der Screenshot konnte nicht geladen werden oder ist zu groß."
					}
					return
				}
				if !Task.isCancelled { imageData = jpeg }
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
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.lg) {
				Label("Gemeldet", systemImage: "checkmark.seal")
					.font(DS.Typo.display)
					.foregroundStyle(DS.success)
					.accessibilityAddTraits(.isHeader)
				Text("Danke für die Meldung!")
				Text("Issue #\(result.index) wurde angelegt.")
				if let url = URL(string: result.url) {
					Link("Issue öffnen", destination: url).frame(minHeight: DS.touchTarget)
				}
				Button("Fertig") { dismiss() }.primaryButton()
			}
			.frame(maxWidth: 540, alignment: .leading)
			.padding(DS.Space.xl)
			.frame(maxWidth: .infinity)
		}
		.foregroundStyle(DS.textPrimary)
		.background(DS.card.ignoresSafeArea())
	}

	// MARK: – Senden

	private func send() {
		guard canSend else { return }
		sending = true
		error = nil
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
	public static func reportContext(server: String) -> [String: String] {
		let info = Bundle.main.infoDictionary
		let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
		let build = info?["CFBundleVersion"] as? String ?? "1"
		return [
			"app": UIDevice.current.userInterfaceIdiom == .pad ? "Horizont (iPad)" : "Horizont (iPhone)",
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
#endif
