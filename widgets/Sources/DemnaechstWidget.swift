import SwiftUI
import WidgetKit
import HorizontKit

struct DemnaechstWidgetView: View {
	@Environment(\.widgetFamily) private var family
	let entry: HorizontEntry

	var body: some View {
		let liste = entry.snapshot?.upcoming(after: entry.todayKey) ?? []
		let ersterTag = liste.first.flatMap { HorizontZeit.datum(dayKey: $0.dayKey) }
		let datum = ersterTag.map { family == .systemSmall ? HorizontZeit.kurzdatum($0) : HorizontZeit.tagText($0) }
		WidgetSeite(snapshot: entry.snapshot, titel: "Demnächst.", zusatz: datum) { farben in
			if liste.isEmpty {
				WidgetLeer(text: "Nichts geplant", symbol: "calendar", farben: farben)
			} else {
				GeometryReader { geo in
					let höhe: CGFloat = family == .systemLarge ? 30 : 28
					let gruppen = gruppen(liste, platz: Int(geo.size.height / höhe))
					VStack(alignment: .leading, spacing: 0) {
						ForEach(gruppen) { gruppe in
							if gruppe.id != liste.first?.dayKey, let tag = HorizontZeit.datum(dayKey: gruppe.id) {
								Text(HorizontZeit.tagText(tag))
									.font(.custom("Georgia-Italic", fixedSize: 14))
									.foregroundStyle(farben.akzent)
									.lineLimit(1)
									.minimumScaleFactor(0.75)
									.frame(height: höhe)
									.widgetAccentable()
							}
							ForEach(gruppe.einträge) { item in
								WidgetZeile(item: item, farben: farben).frame(height: höhe)
							}
						}
					}
				}
			}
		}
	}

	private struct Gruppe: Identifiable {
		let id: String
		var einträge: [WidgetSnapshot.Item]
	}

	/// Der erste Tag steht im Kopf. Weitere Tage nur dann beginnen, wenn
	/// neben dem Datum noch mindestens eine vollständige Zeile Platz hat.
	private func gruppen(_ liste: [WidgetSnapshot.Item], platz: Int) -> [Gruppe] {
		var frei = platz
		var result: [Gruppe] = []
		for item in liste {
			if result.last?.id != item.dayKey {
				if !result.isEmpty { frei -= 1 }
				guard frei > 0 else { break }
				result.append(Gruppe(id: item.dayKey, einträge: []))
			}
			result[result.count - 1].einträge.append(item)
			frei -= 1
			if frei == 0 { break }
		}
		return result
	}
}

struct DemnaechstWidget: Widget {
	static let kind = "de.hott.horizont.demnaechst"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			DemnaechstWidgetView(entry: entry)
		}
		.configurationDisplayName("Demnächst")
		.description("Kommende Termine und Aufgaben, nach Tag sortiert.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
		.contentMarginsDisabled()
	}
}

#if os(iOS)
struct DemnaechstAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.demnaechst.accessory"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			KalenderAccessory(entry: entry, art: .demnächst)
		}
		.configurationDisplayName("Demnächst (kompakt)")
		.description("Der nächste Tag mit Terminen oder Aufgaben.")
		.supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
	}
}
#endif
