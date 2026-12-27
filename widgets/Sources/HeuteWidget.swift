import SwiftUI
import WidgetKit
import HorizontKit

struct HeuteWidgetView: View {
	@Environment(\.widgetFamily) private var family
	let entry: HorizontEntry

	var body: some View {
		let heute = entry.heute
		let datum = family == .systemSmall ? HorizontZeit.kurzdatum(entry.date) : HorizontZeit.tagText(entry.date)
		WidgetSeite(snapshot: entry.snapshot, titel: "Heute.", zusatz: datum) { farben in
			if heute.isEmpty {
				WidgetLeer(text: "Nichts geplant", symbol: "calendar", farben: farben)
			} else {
				WidgetListe(einträge: heute, farben: farben)
			}
			if family == .systemLarge, let snapshot = entry.snapshot {
				let offen = heute.filter { $0.isTask && !$0.completed }.count
				HStack {
					if offen > 0 {
						Text(offen == 1 ? "1 offene Aufgabe" : "\(offen) offene Aufgaben")
							.foregroundStyle(farben.akzent)
							.widgetAccentable()
					}
					Spacer(minLength: 4)
					Text("Stand \(HorizontZeit.uhrzeit(snapshot.generatedAt))")
						.foregroundStyle(farben.sekundär)
				}
				.font(.system(size: 12))
				.lineLimit(1)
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
		.description("Heutige Termine und Aufgaben aus Horizont.")
		.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
		.contentMarginsDisabled()
	}
}

#if os(iOS)
struct HeuteAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.ipad.heute.accessory"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			KalenderAccessory(entry: entry, art: .heute)
		}
		.configurationDisplayName("Heute (kompakt)")
		.description("Was heute noch ansteht.")
		.supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
	}
}

/// Auf dem Sperrbildschirm nur offene Einträge zeigen. Bei „Demnächst“
/// beziehen sich Titel und Liste auf den ersten kommenden Tag mit Einträgen.
struct KalenderAccessory: View {
	enum Art { case heute, aufgaben, demnächst }
	@Environment(\.widgetFamily) private var family
	let entry: HorizontEntry
	let art: Art

	private var einträge: [WidgetSnapshot.Item] {
		guard let snapshot = entry.snapshot else { return [] }
		switch art {
		case .heute: return entry.heute.filter { !$0.completed }
		case .aufgaben: return snapshot.openTasks(entry.todayKey)
		case .demnächst:
			let nächste = snapshot.upcoming(after: entry.todayKey)
			return Array(nächste.prefix { $0.dayKey == nächste.first?.dayKey })
		}
	}

	var body: some View {
		let liste = einträge
		let datum = liste.first.flatMap { HorizontZeit.datum(dayKey: $0.dayKey) }
		let titel = switch art {
		case .heute: "Heute"
		case .aufgaben: "Aufgaben"
		case .demnächst: datum.map(HorizontZeit.kurzdatum) ?? "Demnächst"
		}
		let leer = entry.snapshot == nil ? "In Horizont anmelden" : (art == .aufgaben ? "Alles erledigt" : "Nichts geplant")
		let spät = liste.filter(\.overdue).count
		Group {
			switch family {
			case .accessoryInline:
				zeile(liste, titel: titel, leer: leer, spät: spät)
			case .accessoryCircular:
				kreis(anzahl: liste.count, titel: titel, leer: leer, spät: spät)
			default:
				rechteck(liste, titel: titel, leer: leer)
			}
		}
		.containerBackground(for: .widget) { Color.clear }
	}

	@ViewBuilder
	private func zeile(_ liste: [WidgetSnapshot.Item], titel: String, leer: String, spät: Int) -> some View {
		if let erstes = liste.first {
			if art == .aufgaben {
				let status = spät > 0 ? "\(liste.count) offen · \(spät) überfällig" : "\(liste.count) offen"
				Label(status, systemImage: "checkmark.circle")
			} else {
				let zeit = erstes.isTask || erstes.allDay ? "" : "\(HorizontZeit.zeitText(erstes)) "
				let tag = art == .demnächst ? titel + " " : ""
				Label("\(tag)\(zeit)\(erstes.summary)", systemImage: erstes.isTask ? "checkmark.circle" : "calendar")
			}
		} else {
			Text(leer)
		}
	}

	private func kreis(anzahl: Int, titel: String, leer: String, spät: Int) -> some View {
		ZStack {
			AccessoryWidgetBackground()
			if anzahl > 0 {
				VStack(spacing: 0) {
					Text("\(anzahl)")
						.font(.system(size: 20, weight: .bold).monospacedDigit())
						.widgetAccentable()
					Text(art == .aufgaben ? (spät > 0 ? "\(spät) spät" : "offen") : titel)
						.font(.system(size: 10, weight: .medium))
				}
				.lineLimit(1)
				.minimumScaleFactor(0.65)
				.padding(.horizontal, 6)
				.accessibilityElement(children: .ignore)
				.accessibilityLabel("\(titel), \(anzahl) offen, \(spät) überfällig")
			} else {
				Image(systemName: entry.snapshot == nil ? "person.crop.circle" : "checkmark")
					.accessibilityLabel(leer)
			}
		}
	}

	private func rechteck(_ liste: [WidgetSnapshot.Item], titel: String, leer: String) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(titel)
				.font(.system(size: 13, weight: .bold))
				.widgetAccentable()
			if let notice = entry.snapshot?.notice {
				WidgetHinweis(text: notice, farben: .sperrbildschirm)
			} else if liste.isEmpty {
				Text(leer).font(.caption)
			} else {
				GeometryReader { geo in
					let anzahl = geo.size.height >= 48 ? 2 : 1
					VStack(spacing: 0) {
						ForEach(liste.prefix(anzahl)) { item in
							WidgetZeile(item: item, farben: .sperrbildschirm,
							            heute: art == .aufgaben ? entry.todayKey : nil, kompakt: true)
								.frame(height: geo.size.height / CGFloat(anzahl))
						}
					}
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
#endif
