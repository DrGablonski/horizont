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

struct AufgabenWidgetView: View {
	@Environment(\.widgetFamily) private var family
	let entry: HorizontEntry

	var body: some View {
		let offen = entry.snapshot?.openTasks(entry.todayKey) ?? []
		let spät = offen.filter(\.overdue).count
		let zusatz = family == .systemSmall ? "\(offen.count)" :
			(spät > 0 ? "\(offen.count) offen · \(spät) überfällig" : "\(offen.count) offen")
		WidgetSeite(snapshot: entry.snapshot, titel: "Aufgaben.", zusatz: offen.isEmpty ? nil : zusatz) { farben in
			if offen.isEmpty {
				WidgetLeer(text: "Alles erledigt", symbol: "checkmark.circle", farben: farben)
			} else {
				WidgetListe(einträge: offen, farben: farben, heute: entry.todayKey)
			}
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
		.contentMarginsDisabled()
	}
}

#if os(iOS)
struct AufgabenAccessoryWidget: Widget {
	static let kind = "de.hott.horizont.aufgaben.accessory"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: Self.kind, provider: HorizontProvider()) { entry in
			KalenderAccessory(entry: entry, art: .aufgaben)
		}
		.configurationDisplayName("Aufgaben (kompakt)")
		.description("Offene und überfällige Aufgaben auf dem Sperrbildschirm.")
		.supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
	}
}
#endif
