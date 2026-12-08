import HorizontKit
import Foundation
import WidgetKit

// MARK: – Widget-Daten (iPhone-App → Widgets über App Group)

/// Kompakter Snapshot mehrerer Tage für die Widgets. Der Snapshot deckt ab
/// `todayKey` die kommenden Tage ab, damit das Widget nach Mitternacht ohne
/// Netz auf den neuen Tag wechseln kann; das Widget wählt den Tag zur
/// Anzeigezeit (`day(for:)`).
struct WidgetSnapshot: Codable {
	struct Entry: Codable {
		let id: String
		let summary: String
		let time: String?       // "HH:mm", nil bei ganztägig
		let isTask: Bool
		let completed: Bool
		let overdue: Bool
		let colorHex: String?   // Kalenderfarbe
	}

	struct Day: Codable {
		let dayKey: String      // YYYY-MM-DD
		let entries: [Entry]
	}

	let generatedAt: Date
	let days: [Day]
	let openTasks: Int          // offene Aufgaben über alle Horizonte

	/// Day-Key (YYYY-MM-DD) eines Datums im lokalen Kalender.
	static func dayKey(for date: Date) -> String {
		Fmt.dayKeyFormatter.string(from: date)
	}

	/// Anzeige-Label eines Tages, z. B. "Montag, 10. November".
	static func label(for date: Date) -> String {
		labelFormatter.string(from: date)
	}

	private static let labelFormatter: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.dateFormat = "EEEE, d. MMMM"
		return f
	}()

	/// Tag, der zum angegebenen Datum passt; nil, wenn der Snapshot
	/// (ältere Dateien) diesen Tag nicht abdeckt.
	func day(for date: Date) -> Day? {
		let key = WidgetSnapshot.dayKey(for: date)
		return days.first { $0.dayKey == key }
	}

	/// Beispieldaten für Vorschau/Placeholder.
	static let sample = WidgetSnapshot(
		generatedAt: .now,
		days: [
			Day(dayKey: dayKey(for: .now), entries: [
				Entry(id: "1", summary: "Mathe-Nachhilfe", time: "16:00",
				      isTask: false, completed: false, overdue: false, colorHex: "#2563EB"),
				Entry(id: "2", summary: "Arbeitsblatt abgeben", time: nil,
				      isTask: true, completed: false, overdue: false, colorHex: "#059669"),
			]),
		],
		openTasks: 3
	)
}

enum WidgetSnapshotSupport {
	private static var fileURL: URL? {
		AppGroup.container?.appendingPathComponent("widget-snapshot.json")
	}

	/// Nach jedem Home-Load: Snapshot schreiben + Widgets neu laden.
	static func publish(_ home: MainEventsResponse) {
		// Events gleicher Tage über alle Panels hinweg zusammenführen;
		// nur Tage ab heute sind für das Widget interessant.
		var byDay: [String: [WidgetSnapshot.Entry]] = [:]
		for panel in home.panels {
			for day in panel.days where day.dayKey >= home.todayKey {
				let isToday = day.dayKey == home.todayKey
				for ev in day.events {
					byDay[day.dayKey, default: []].append(WidgetSnapshot.Entry(
						id: ev.id,
						summary: ev.summary,
						time: ev.allDay ? nil : Fmt.time(ev.startMs),
						isTask: ev.kind == "task",
						completed: ev.completed == true,
						overdue: isToday && ev.overdue == true,  // überfällig nur für heute
						colorHex: ev.calendarColor))
				}
			}
		}
		let open = home.panels
			.flatMap(\.days)
			.flatMap(\.events)
			.filter { $0.kind == "task" && $0.completed != true }
			.count

		let days = byDay
			.sorted { $0.key < $1.key }
			.prefix(7)  // höchstens 7 Tage
			.map { key, entries in
				WidgetSnapshot.Day(
					dayKey: key,
					entries: entries.sorted { ($0.time ?? "99:99") < ($1.time ?? "99:99") })
			}

		save(WidgetSnapshot(generatedAt: .now, days: Array(days), openTasks: open))
		WidgetCenter.shared.reloadAllTimelines()
	}

	static func load() -> WidgetSnapshot? {
		guard let url = fileURL,
		      let data = try? Data(contentsOf: url) else { return nil }
		return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
	}

	static func save(_ snapshot: WidgetSnapshot) {
		guard let url = fileURL,
		      let data = try? JSONEncoder().encode(snapshot) else { return }
		try? data.write(to: url, options: .atomic)
	}
}
