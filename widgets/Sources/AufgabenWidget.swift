import SwiftUI
import WidgetKit
import HorizontKit
import AppIntents

// MARK: – App Intent „Aufgabe abhaken"

/// Markiert eine Aufgabe aus dem Widget als erledigt – nutzt denselben Pfad
/// (`WidgetBridge.completeTask`) wie die App.
struct CompleteTaskIntent: AppIntent {
	static var title: LocalizedStringResource = "Aufgabe abhaken"
	static var description = IntentDescription("Markiert eine Aufgabe in Horizont als erledigt.")

	@Parameter(title: "Kalender")
	var calendarId: String

	@Parameter(title: "Aufgabe")
	var uid: String

	init() {}

	init(calendarId: String, uid: String) {
		self.calendarId = calendarId
		self.uid = uid
	}

	func perform() async throws -> some IntentResult {
		await WidgetBridge.completeTask(groupID: AppGroup.id,
										calendarId: calendarId,
										uid: uid)
		return .result()
	}
}

// MARK: – Aufgaben

/// Zeilenzahl pro Family – konservativ, damit nichts abgeschnitten wird.
private func aufgabenMaxZeilen(_ family: WidgetFamily) -> Int {
	switch family {
	case .systemLarge: return 7
	case .systemMedium: return 3
	default: return 3
	}
}

struct AufgabenWidgetView: View {
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme

	let entry: HorizontEntry

	private var farben: WidgetFarben {
		WidgetFarben(accent: entry.accent, scheme: scheme)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.sm) {
			WidgetKopf(title: "Aufgaben",
					   unterzeile: unterzeile,
					   farben: farben)
			if let snapshot = entry.snapshot {
				inhalt(snapshot)
				Spacer(minLength: 0)
				if let notice = snapshot.notice {
					WidgetHinweis(text: notice, farben: farben)
				}
			} else {
				KeinSnapshotView(farben: farben)
			}
		}
		.containerBackground(for: .widget) { WidgetHintergrund(accent: entry.accent) }
	}

	private var unterzeile: String? {
		guard let snapshot = entry.snapshot else { return nil }
		let offen = snapshot.openTasks(entry.todayKey)
		let überfällig = offen.filter(\.overdue).count
		let total = offen.count
		if total == 0 { return "alles erledigt" }
		return überfällig > 0
			? "\(total) offen · \(überfällig) überfällig"
			: "\(total) offen"
	}

	@ViewBuilder
	private func inhalt(_ snapshot: WidgetSnapshot) -> some View {
		let offen = snapshot.openTasks(entry.todayKey)
		if offen.isEmpty {
			HStack(spacing: WSRaster.xs) {
				Image(systemName: "checkmark.circle")
					.font(.system(size: 11))
					.foregroundStyle(farben.success)
				Text("Keine offenen Aufgaben")
					.font(.system(size: 11))
					.foregroundStyle(farben.textSecondary)
			}
			.padding(.vertical, WSRaster.xs)
		} else {
			VStack(alignment: .leading, spacing: WSRaster.xs + 1) {
				ForEach(offen.prefix(aufgabenMaxZeilen(family))) { item in
					zeile(item)
				}
				let rest = offen.count - aufgabenMaxZeilen(family)
				if rest > 0 {
					Text("+\(rest) weitere")
						.font(.system(size: 10))
						.foregroundStyle(farben.textTertiary)
				}
			}
		}
	}

	/// Eine Aufgabe mit Abhak-Knopf; überfällige rot.
	private func zeile(_ item: WidgetSnapshot.Item) -> some View {
		HStack(spacing: WSRaster.xs + 2) {
			Button(intent: CompleteTaskIntent(calendarId: item.calendarId, uid: item.uid)) {
				Image(systemName: item.overdue ? "exclamationmark.circle" : "circle")
					.font(.system(size: 13))
					.foregroundStyle(item.overdue ? farben.danger : farben.textTertiary)
					.frame(minWidth: 28, minHeight: 28)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			VStack(alignment: .leading, spacing: 0) {
				Text(item.summary)
					.font(.system(size: 12))
					.foregroundStyle(item.overdue ? farben.danger : farben.textPrimary)
					.lineLimit(1)
				if item.dayKey != entry.todayKey {
					Text(HorizontZeit.tagText(HorizontZeit.datum(dayKey: item.dayKey) ?? entry.date))
						.font(.system(size: 9))
						.foregroundStyle(farben.textTertiary)
						.lineLimit(1)
				}
			}
			Spacer(minLength: 0)
		}
	}
}

struct AufgabenWidget: Widget {
	static let kind = "de.hott.horizont.aufgaben"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			AufgabenWidgetView(entry: entry)
		}
		.configurationDisplayName("Aufgaben")
		.description("Offene Aufgaben aus Horizont – direkt abhakbar.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
	}
}

// MARK: – Aufgaben (Sperrbildschirm, Accessory circular – nur iOS)

#if os(iOS)
struct AufgabenAccessoryView: View {
	let entry: HorizontEntry

	private var aufgaben: [WidgetSnapshot.Item] {
		entry.snapshot?.openTasks(entry.todayKey) ?? []
	}

	var body: some View {
		let total = aufgaben.count
		let überfällig = aufgaben.filter(\.overdue).count
		ZStack {
			AccessoryWidgetBackground()
			VStack(spacing: 0) {
				Text("\(total)")
					.font(.system(size: 20, weight: .semibold).monospacedDigit())
					.foregroundStyle(.primary)
				Text(überfällig > 0 ? "\(überfällig) spät" : "offen")
					.font(.system(size: 8))
					.foregroundStyle(.secondary)
			}
		}
		.accessibilityLabel(
			überfällig > 0
				? "\(total) offene Aufgaben, \(überfällig) überfällig"
				: "\(total) offene Aufgaben")
		.containerBackground(for: .widget) { Color.clear }
	}
}

struct AufgabenAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.aufgaben.accessory"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			AufgabenAccessoryView(entry: entry)
		}
		.configurationDisplayName("Aufgaben (Anzahl)")
		.description("Anzahl offener Aufgaben im runden Sperrbildschirm-Widget.")
		.supportedFamilies([.accessoryCircular])
	}
}
#endif