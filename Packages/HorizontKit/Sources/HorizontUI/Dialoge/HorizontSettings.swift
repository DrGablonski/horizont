#if canImport(UIKit) && os(iOS)
import HorizontKit
import SwiftUI
import UIKit

@MainActor
public protocol DialogSettingsStore: EntryStore {
	var calendarsLoaded: Bool { get }
	var calendarsError: String? { get set }
	var connections: [ConnectionView] { get }
	var providerPresets: [ProviderPreset] { get }
	func loadConnections() async
	func loadProviderPresets() async
	func setPrimaryConnection(_ id: String) async -> String?
	func testConnection(id: String) async -> TestResult?
	func toggleCalendarVisibility(_ id: String) async
	func setDefaultCalendar(_ id: String) async
	func clearDefaultCalendar(_ id: String) async
	func updateCalendarEdit(_ id: String, patch: [String: Any]) async -> String?
	func createCalendar(connectionId: String, name: String, color: String) async -> String?
	func deleteCalendar(_ id: String, name: String) async -> String?
}

@MainActor @Observable
final class SettingsContext {
	let store: any DialogSettingsStore
	let client: APIClient

	init(store: any DialogSettingsStore, client: APIClient) {
		self.store = store
		self.client = client
	}
}

public struct HorizontSettings<General: View>: View {
	private enum Area: String, CaseIterable, Identifiable {
		case general = "Allgemein"
		case account = "Konto"
		case sources = "Kalenderquellen"
		case categories = "Kategorien"
		case notifications = "Mitteilungen"
		case integrations = "Integrationen"

		var id: String { rawValue }

		var icon: String {
			switch self {
			case .general: "gearshape"
			case .account: "person.crop.circle"
			case .sources: "calendar"
			case .categories: "tag"
			case .notifications: "bell"
			case .integrations: "point.3.connected.trianglepath.dotted"
			}
		}
	}

	@Environment(\.dynamicTypeSize) private var typeSize
	@AppStorage("hz.settingsArea") private var savedArea = Area.general.rawValue
	@State private var update: UpdateRelease?
	@State private var checking = false
	@State private var checked = false
	@State private var showAccountLogout = false
	@State private var showServerChange = false

	private let context: SettingsContext
	private let username: String
	private let logout: () async -> Void
	private let changeServer: (URL) async -> Void
	private let general: General

	public init(store: any DialogSettingsStore, client: APIClient, username: String,
	            logout: @escaping () async -> Void, changeServer: @escaping (URL) async -> Void,
	            @ViewBuilder general: () -> General) {
		context = SettingsContext(store: store, client: client)
		self.username = username
		self.logout = logout
		self.changeServer = changeServer
		self.general = general()
	}

	public var body: some View {
		GeometryReader { geometry in
			// Nach Breite statt Größenklasse: Blätter auf dem iPad melden „compact“,
			// auch wenn Platz für die Seitenleiste wie am Mac ist.
			if geometry.size.width >= 600 && !typeSize.isAccessibilitySize {
				let active = Area(rawValue: savedArea) ?? .general
				HStack(spacing: 0) {
					ScrollView {
						VStack(alignment: .leading, spacing: DS.Space.xs) {
							ForEach(Area.allCases) { area in
								Button { savedArea = area.rawValue } label: { areaLabel(area, active: active == area) }
									.buttonStyle(.plain)
									.accessibilityAddTraits(active == area ? .isSelected : [])
							}
						}
						.padding(DS.Space.sm)
					}
					.frame(width: 205)
					.frame(maxHeight: .infinity)
					.background(DS.sidebar)
					Divider()
					VStack(alignment: .leading, spacing: 0) {
						Text(active.rawValue)
							.font(DS.Typo.display)
							.accessibilityAddTraits(.isHeader)
							.padding(.horizontal, DS.Space.xl)
							.padding(.top, DS.Space.lg)
						page(active)
							.id(active)
					}
					.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				}
			} else {
				ScrollView {
					VStack(spacing: DS.Space.xs) {
						ForEach(Area.allCases) { area in
							NavigationLink {
								page(area)
									// Aufgeschobene Seiten erben nichts von der Übersicht.
									.modifier(SettingsChrome(context: context))
									.navigationTitle(area.rawValue)
									.navigationBarTitleDisplayMode(.inline)
							} label: {
								areaLabel(area, active: false, showsArrow: true)
							}
							.buttonStyle(.plain)
						}
					}
					.settingsContent()
				}
			}
		}
		.navigationTitle("Einstellungen")
		.navigationBarTitleDisplayMode(.inline)
		.modifier(SettingsChrome(context: context))
		.task { await checkUpdate() }
		.sheet(isPresented: $showServerChange) {
			ServerChangeDialog(current: context.client.baseURL, change: changeServer)
		}
		.alert("Von Horizont abmelden?", isPresented: $showAccountLogout) {
			Button("Abbrechen", role: .cancel) {}
			Button("Abmelden", role: .destructive) { Task { await logout() } }
		}
	}

	private func areaLabel(_ area: Area, active: Bool, showsArrow: Bool = false) -> some View {
		HStack(spacing: DS.Space.sm) {
			Image(systemName: area.icon)
				.frame(width: DS.Space.xl)
				.foregroundStyle(active ? DS.accent : DS.textSecondary)
			Text(area.rawValue).font(active ? DS.Typo.rowTitle : .body)
			Spacer(minLength: 0)
			if showsArrow { Image(systemName: "chevron.right").foregroundStyle(DS.textTertiary) }
		}
		.frame(minHeight: DS.touchTarget)
		.padding(.horizontal, DS.Space.md)
		.background(active ? DS.tintSoft : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.md))
		.contentShape(Rectangle())
	}

	@ViewBuilder private func page(_ area: Area) -> some View {
		switch area {
		case .general:
			scrollingPage {
				general
				DialogSettingsSection("Softwareupdates") {
					let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
					let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
					Text("Version \(version) (\(build))")
					Button(checking ? "Wird gesucht …" : "Nach Updates suchen") {
						Task { await checkUpdate() }
					}
					.ghostButton()
					.disabled(checking)
					if let update {
						Link(destination: update.pageURL) {
							Label("\(update.title) verfügbar", systemImage: "arrow.down.circle")
								.frame(minHeight: DS.touchTarget)
						}
						Text("Neue Versionen werden per AltStore, SideStore oder Sideloadly installiert.")
							.font(DS.Typo.meta)
							.foregroundStyle(DS.textSecondary)
					} else if checked, !checking {
						Text("Kein Update-Hinweis verfügbar.").font(DS.Typo.meta)
					}
				}
			}
		case .account:
			scrollingPage {
				DialogSettingsSection("Profil") {
					Text("Angemeldet als \(username)")
					Button("Abmelden …") { showAccountLogout = true }.ghostButton()
				}
				DialogSettingsSection("Server") {
					Text("Aktive Serveradresse").font(DS.Typo.metaStrong)
					Text(context.client.baseURL.absoluteString)
						.textSelection(.enabled)
						.foregroundStyle(DS.textSecondary)
					Button("Server wechseln …") { showServerChange = true }.ghostButton()
				}
			}
		case .sources:
			ConnectionsPage()
		case .categories:
			CategoriesPage()
		case .notifications:
			scrollingPage {
				DialogSettingsSection("Mitteilungen auf diesem Gerät") {
					TerminReminderControls(home: context.store.home)
					NotificationTests(home: context.store.home)
				}
			}
		case .integrations:
			scrollingPage {
				WebhookSettings()
				ApiTokenSettings()
			}
		}
	}

	private func scrollingPage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
		ScrollView {
			VStack(alignment: .leading, spacing: DS.Space.xl, content: content)
				.settingsContent()
		}
		.scrollDismissesKeyboard(.interactively)
	}

	private func checkUpdate() async {
		guard !checking else { return }
		checking = true
		defer { checking = false }
		let latest = await UpdateCheck.fetchNewest()
		guard !Task.isCancelled else { return }
		update = latest.flatMap { UpdateCheck.isNewer($0, than: UpdateCheck.currentBuild()) ? $0 : nil }
		checked = true
	}
}

/// Fläche, Farben und Kontext aller Einstellungsseiten.
private struct SettingsChrome: ViewModifier {
	let context: SettingsContext

	func body(content: Content) -> some View {
		content
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.background(DS.background.ignoresSafeArea())
			.foregroundStyle(DS.textPrimary)
			.tint(DS.accent)
			.environment(context)
	}
}

public struct DialogSettingsSection<Content: View>: View {
	private let title: String
	private let content: Content

	public init(_ title: String, @ViewBuilder content: () -> Content) {
		self.title = title
		self.content = content()
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: DS.Space.sm) {
			Text(title)
				.font(DS.Typo.cardTitle)
				.accessibilityAddTraits(.isHeader)
			content
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

extension View {
	func settingsContent() -> some View {
		frame(maxWidth: 680, alignment: .leading)
			.padding(DS.Space.xl)
			.frame(maxWidth: .infinity, alignment: .leading)
	}
}

private struct ServerChangeDialog: View {
	let current: URL
	let change: (URL) async -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var address = ""
	@State private var confirm = false

	private var target: URL? {
		let raw = address.settingsTrimmed
		guard !raw.isEmpty else { return nil }
		let full = raw.contains("://") ? raw : "https://\(raw)"
		guard var parts = URLComponents(string: full), let host = parts.host, !host.isEmpty,
		      ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
		      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else {
			return nil
		}
		while parts.path.hasSuffix("/") { parts.path.removeLast() }
		guard let url = parts.url, url != current else { return nil }
		return url
	}

	var body: some View {
		DialogEditor(title: "Server wechseln", saveTitle: "Weiter", saveIdentifier: "server.change",
		             saving: false, canSave: target != nil, hasChanges: !address.isEmpty,
		             error: nil, save: { confirm = true }) {
			DialogField("Adresse") {
				TextField("Neue Serveradresse", text: $address, prompt: dsPrompt("https://horizont.example"))
					.accessibilityLabel("Neue Serveradresse")
					.keyboardType(.URL)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
					.dsField()
			}
			Text("Du wirst vom jetzigen Server abgemeldet. Die neue Adresse steht dann im Anmeldefenster.")
				.font(DS.Typo.meta)
				.foregroundStyle(DS.textSecondary)
		}
		.alert("Abmelden und Server wechseln?", isPresented: $confirm, presenting: target) { url in
			Button("Abbrechen", role: .cancel) {}
			Button("Abmelden und wechseln", role: .destructive) {
				dismiss()
				Task { await change(url) }
			}
		} message: { url in
			Text("Neue Serveradresse: \(url.absoluteString)")
		}
	}
}

struct SuccessFlash: View {
	let text: String
	var body: some View {
		Label(text, systemImage: "checkmark.circle.fill")
			.font(DS.Typo.meta)
			.foregroundStyle(DS.success)
	}
}
#endif
