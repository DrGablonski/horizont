import SwiftUI
import WidgetKit
import HorizontKit

// MARK: – Demnächst

/// Gruppen (Wochentag + Datum) für die kommenden Einträge.
private struct DemnaechstGruppe: Identifiable {
	let id: String          // dayKey
	let datum: Date
	var einträge: [WidgetSnapshot.Item]
}

/// Zeilenbudget je Family; Tagesüberschriften zählen mit.
private func demnaechstBudget(_ family: WidgetFamily) -> Int {
	family == .systemLarge ? 13 : 4
}

/// Füllt Tag für Tag auf, bis das Budget aufgebraucht ist.
private func demnaechstZuschneiden(_ gruppen: [DemnaechstGruppe], budget: Int) -> [DemnaechstGruppe] {
	var frei = budget
	var sichtbar: [DemnaechstGruppe] = []
	for var gruppe in gruppen {
		guard frei >= 2 else { break }
		gruppe.einträge = Array(gruppe.einträge.prefix(frei - 1))
		frei -= gruppe.einträge.count + 1
		sichtbar.append(gruppe)
	}
	return sichtbar
}

struct DemnaechstWidgetView: View {
	@Environment(\.widgetFamily) private var family
	@Environment(\.colorScheme) private var scheme

	let entry: HorizontEntry

	private var farben: WidgetFarben {
		WidgetFarben(accent: entry.accent, scheme: scheme)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: WSRaster.sm) {
			WidgetKopf(title: "Demnächst",
					   unterzeile: nil,
					   farben: farben)
			if let snapshot = entry.snapshot {
				inhalt(snapshot)
				Spacer(minLength: 0)
			} else {
				KeinSnapshotView(farben: farben)
			}
		}
		.containerBackground(for: .widget) { WidgetHintergrund(accent: entry.accent) }
	}

	@ViewBuilder
	private func inhalt(_ snapshot: WidgetSnapshot) -> some View {
		let gruppen = gruppen(snapshot)
		if gruppen.isEmpty {
			HStack(spacing: WSRaster.xs) {
				Image(systemName: "calendar")
					.font(.system(size: 11))
					.foregroundStyle(farben.textTertiary)
				Text("Nichts Geplantes")
					.font(.system(size: 11))
					.foregroundStyle(farben.textSecondary)
			}
			.padding(.vertical, WSRaster.xs)
		} else {
			VStack(alignment: .leading, spacing: WSRaster.xs + 2) {
				ForEach(demnaechstZuschneiden(gruppen, budget: demnaechstBudget(family))) { gruppe in
					gruppenspalte(gruppe)
				}
			}
		}
	}

	private func gruppenspalte(_ gruppe: DemnaechstGruppe) -> some View {
		VStack(alignment: .leading, spacing: WSRaster.xs) {
			Text(HorizontZeit.tagText(gruppe.datum))
				.font(.system(size: 10, weight: .semibold))
				.foregroundStyle(farben.accent)
				.lineLimit(1)
			ForEach(gruppe.einträge) { item in
				WidgetZeile(item: item, farben: farben)
			}
		}
	}

	/// Kommende Einträge nach Tag gruppiert (Reihenfolge wie `upcoming`).
	private func gruppen(_ snapshot: WidgetSnapshot) -> [DemnaechstGruppe] {
		let kommend = snapshot.upcoming(after: entry.todayKey)
		var ergebnis: [DemnaechstGruppe] = []
		for item in kommend {
			if let i = ergebnis.firstIndex(where: { $0.id == item.dayKey }) {
				ergebnis[i].einträge.append(item)
			} else {
				ergebnis.append(DemnaechstGruppe(
					id: item.dayKey,
					datum: HorizontZeit.datum(dayKey: item.dayKey) ?? entry.date,
					einträge: [item]))
			}
		}
		return ergebnis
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
		.supportedFamilies([.systemMedium, .systemLarge])
	}
}