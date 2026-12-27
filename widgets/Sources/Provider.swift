import Foundation
import SwiftUI
import WidgetKit
import HorizontKit

// MARK: – Gemeinsamer Timeline-Eintrag

/// Ein Widget-Zustand: Zeitpunkt + Snapshot aus der App Group.
///
/// Alle Widgets nutzen denselben Entry-Typ. `todayKey` wird immer aus
/// `entry.date` abgeleitet, damit ein Eintrag, der über Mitternacht gerendert
/// wird, auch den richtigen Tag zeigt.
struct HorizontEntry: WidgetKit.TimelineEntry {
	let date: Date
	/// nil = die App hat noch nie einen Snapshot geschrieben (nicht angemeldet).
	let snapshot: WidgetSnapshot?

	/// Tag-Key dieses Eintrags („YYYY-MM-DD").
	var todayKey: String { WidgetSnapshot.dayKey(for: date) }

	/// Termine bis zu ihrem Ende, ganztägige Einträge und Aufgaben.
	var heute: [WidgetSnapshot.Item] {
		let jetzt = Int(date.timeIntervalSince1970 * 1000)
		return snapshot?.todayItems(todayKey).filter { $0.isTask || $0.allDay || $0.endMs > jetzt } ?? []
	}
}

// MARK: – Zeit-Helfer

enum HorizontZeit {
	/// Uhrzeit „HH:mm" (de_DE).
	static func uhrzeit(_ date: Date) -> String {
		uhrzeitFormat.string(from: date)
	}

	static func kurzdatum(_ date: Date) -> String {
		kurzFormat.string(from: date)
	}

	/// Wochentag und Datum wie im Kopf der App.
	static func tagText(_ date: Date) -> String {
		tagFormat.string(from: date)
	}

	/// Uhrzeit oder „ganztägig" für einen Eintrag.
	static func zeitText(_ item: WidgetSnapshot.Item) -> String {
		if item.allDay || item.isTask { return "ganztägig" }
		return uhrzeit(Date(timeIntervalSince1970: Double(item.startMs) / 1000))
	}

	/// „YYYY-MM-DD" → Datum (Mitternacht im lokalen Kalender).
	static func datum(dayKey: String) -> Date? {
		dayKeyFormat.date(from: dayKey)
	}

	/// Nächster Zeitpunkt kurz nach Mitternacht (00:01) – Tageswechsel.
	static func naechsteMitternacht(after date: Date) -> Date {
		Calendar.current.nextDate(after: date,
								  matching: DateComponents(hour: 0, minute: 1),
								  matchingPolicy: .nextTime) ?? date.addingTimeInterval(3600)
	}

	/// Reload-Zeitpunkte: jetzt, jedes Ende der heutigen Termine mit Uhrzeit
	/// (damit der Wechsel „läuft gerade" ohne App-Neustart sichtbar wird) und
	/// kurz nach Mitternacht. Nur Enden zwischen jetzt und Mitternacht zählen;
	/// ganztägige Einträge und Aufgaben haben keinen sinnvollen Endzeitpunkt.
	static func zeitpunkte(fuer date: Date, snapshot: WidgetSnapshot?) -> [Date] {
		let mitternacht = naechsteMitternacht(after: date)
		var punkte: [Date] = [date]
		if let snapshot {
			for item in snapshot.todayItems(WidgetSnapshot.dayKey(for: date))
			where !item.allDay && !item.isTask {
				let ende = Date(timeIntervalSince1970: Double(item.endMs) / 1000)
				if ende > date, ende < mitternacht, !punkte.contains(ende) { punkte.append(ende) }
			}
		}
		if !punkte.contains(mitternacht) { punkte.append(mitternacht) }
		return punkte.sorted()
	}

	// Formatter sind teuer – einmal anlegen. Zeitzone folgt dem System
	// (`autoupdatingCurrent`), damit ein Zonenwechsel greift.
	private static func formatter(_ muster: String, locale: String) -> DateFormatter {
		let f = DateFormatter()
		f.locale = Locale(identifier: locale)
		f.timeZone = .autoupdatingCurrent
		f.dateFormat = muster
		return f
	}

	private static let uhrzeitFormat = formatter("HH:mm", locale: "de_DE")
	private static let kurzFormat = formatter("dd.MM.", locale: "de_DE")
	private static let tagFormat = formatter("EEEE, d. MMMM", locale: "de_DE")
	private static let dayKeyFormat = formatter("yyyy-MM-dd", locale: "en_US_POSIX")
}

// MARK: – Snapshot-Lesen

/// Liest den von der App geschriebenen Snapshot aus der App Group.
/// Die Group-ID kommt aus `AppGroup.id` der jeweiligen App.
enum HorizontSnapshot {
	static func load() -> WidgetSnapshot? {
		WidgetBridge.store(groupID: AppGroup.id)?.load()
	}
}

// MARK: – Timeline-Provider

/// Gemeinsamer Provider für alle Widgets: liest den App-Group-Snapshot und
/// plant Reloads an den Zeitpunkten aus `HorizontZeit.zeitpunkte`.
/// Die App stößt nach jeder Datenänderung zusätzlich `reloadAllTimelines()` an.
struct HorizontProvider: TimelineProvider {
	func placeholder(in context: Context) -> HorizontEntry {
		HorizontEntry(date: Date(), snapshot: .sample)
	}

	func getSnapshot(in context: Context, completion: @escaping (HorizontEntry) -> Void) {
		completion(HorizontEntry(date: Date(),
		                         snapshot: HorizontSnapshot.load() ?? (context.isPreview ? .sample : nil)))
	}

	func getTimeline(in context: Context, completion: @escaping (Timeline<HorizontEntry>) -> Void) {
		let jetzt = Date()
		let snapshot = HorizontSnapshot.load()
		let einträge = HorizontZeit.zeitpunkte(fuer: jetzt, snapshot: snapshot)
			.map { HorizontEntry(date: $0, snapshot: snapshot) }
		completion(Timeline(entries: einträge,
		                    policy: .after(HorizontZeit.naechsteMitternacht(after: jetzt))))
	}
}
