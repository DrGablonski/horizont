import SwiftUI
import WidgetKit
import HorizontKit

// MARK: – Heute (Home-Screen)

/// Zeilenzahl pro Family – bewusst konservativ, damit nichts abgeschnitten wird.
private func heuteMaxZeilen(_ family: WidgetFamily) -> Int {
	switch family {
	case .systemLarge: return 9
	case .systemMedium: return 3
	default: return 2
	}
}

struct HeuteWidgetView: View {
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme

	let entry: HorizontEntry

	private var farben: WidgetFarben {
		WidgetFarben(accent: entry.accent, scheme: scheme)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.sm) {
			WidgetKopf(title: "Heute",
					   unterzeile: HorizontZeit.tagText(entry.date),
					   farben: farben)
			if let snapshot = entry.snapshot {
				inhalt(snapshot)
				Spacer(minLength: 0)
				fusszeile(snapshot)
			} else {
				KeinSnapshotView(farben: farben)
			}
		}
		.containerBackground(for: .widget) { WidgetHintergrund(accent: entry.accent) }
	}

	@ViewBuilder
	private func inhalt(_ snapshot: WidgetSnapshot) -> some View {
		// Vorbeigegangene Termine mit Uhrzeit belegen keine Zeilen.
		let jetztMs = Int(entry.date.timeIntervalSince1970 * 1000)
		let einträge = snapshot.todayItems(entry.todayKey)
			.filter { $0.allDay || $0.isTask || $0.endMs > jetztMs }
		if einträge.isEmpty {
			HStack(spacing: WSRaster.xs) {
				Image(systemName: "calendar")
					.font(.system(size: 11))
					.foregroundStyle(farben.textTertiary)
				Text("Heute nichts eingetragen")
					.font(.system(size: 11))
					.foregroundStyle(farben.textSecondary)
			}
			.padding(.vertical, WSRaster.xs)
		} else {
			let max = heuteMaxZeilen(family)
			VStack(alignment: .leading, spacing: WSRaster.xs + 1) {
				ForEach(einträge.prefix(max)) { item in
					WidgetZeile(item: item, farben: farben,
							ohneZeit: family == .systemSmall && (item.allDay || item.isTask))
				}
				let rest = einträge.count - max
				if rest > 0 {
					Text("+\(rest) weitere")
						.font(.system(size: 10))
						.foregroundStyle(farben.textTertiary)
				}
			}
		}
	}

	@ViewBuilder
	private func fusszeile(_ snapshot: WidgetSnapshot) -> some View {
		if let notice = snapshot.notice {
			WidgetHinweis(text: notice, farben: farben)
		}
		if family == .systemLarge {
			HStack(spacing: WSRaster.sm) {
				let offen = snapshot.todayItems(entry.todayKey)
					.filter { $0.isTask && !$0.completed }.count
				if offen > 0 {
					Text("\(offen) offene Aufgaben")
						.font(.system(size: 10, weight: .medium))
						.foregroundStyle(farben.accent)
						.lineLimit(1)
				}
				Spacer(minLength: 0)
				WidgetStand(date: snapshot.generatedAt, farben: farben)
			}
		}
	}
}

struct HeuteWidget: Widget {
	static let kind = "de.hott.horizont.ipad.heute"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			HeuteWidgetView(entry: entry)
		}
		.configurationDisplayName("Heute")
		.description("Heutige Termine und offene Aufgaben aus Horizont.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
	}
}

// MARK: – Heute (Sperrbildschirm,Accessory rectangular – nur iOS)

#if os(iOS)
struct HeuteAccessoryView: View {
	@Environment(\.colorScheme) private var scheme

	let entry: HorizontEntry

	private var farben: WidgetFarben {
		WidgetFarben(accent: entry.accent, scheme: scheme)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.xxs + 1) {
			if let snapshot = entry.snapshot {
				// Nur Anstehendes: keine vorbeigegangenen Termine, nichts Erledigtes.
				let jetztMs = Int(entry.date.timeIntervalSince1970 * 1000)
				let einträge = Array(snapshot.todayItems(entry.todayKey)
					.filter { $0.isTask ? !$0.completed : ($0.allDay || $0.endMs > jetztMs) }
					.prefix(2))
				if einträge.isEmpty {
					Text("Heute: nichts")
						.font(.system(size: 11, weight: .semibold))
						.foregroundStyle(.primary)
				} else {
					ForEach(einträge) { item in
						HStack(spacing: WSRaster.xxs + 2) {
							Text(HorizontZeit.zeitText(item))
								.font(.system(size: 10).monospacedDigit())
								.foregroundStyle(.secondary)
							Text(item.summary)
								.font(.system(size: 12))
								.foregroundStyle(item.completed ? Color.secondary : Color.primary)
								.lineLimit(1)
						}
					}
				}
			} else {
				Text("Heute")
					.font(.system(size: 11, weight: .semibold))
					.foregroundStyle(.primary)
				Text("In der App anmelden")
					.font(.system(size: 11))
					.foregroundStyle(.secondary)
			}
			Spacer(minLength: 0)
		}
		.containerBackground(for: .widget) { Color.clear }
	}
}

struct HeuteAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.ipad.heute.accessory"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			HeuteAccessoryView(entry: entry)
		}
		.configurationDisplayName("Heute (kompakt)")
		.description("Nächste Termine fürs Sperrbildschirm-Widget.")
		.supportedFamilies([.accessoryRectangular])
	}
}
#endif