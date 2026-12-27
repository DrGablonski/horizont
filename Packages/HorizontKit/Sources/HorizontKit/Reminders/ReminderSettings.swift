import Foundation

/// Mitteilungseinstellungen von iPhone und iPad (nur dieses Gerät). Gleiche
/// Auswahl wie `MacNotifySettings` in der Mac-App; iOS fragt aber erst nach der
/// Erlaubnis, wenn man Mitteilungen einschaltet.
public struct ReminderSettings: Equatable, Sendable {
	/// Master-Schalter für alle Mitteilungen.
	public var master = false
	/// Erinnerung vor Beginn eines Termins.
	public var eventsOn = true
	/// Vorlauf in Minuten (0 = genau zum Beginn).
	public var eventLead = 10
	/// Tagesplan (Termine + Aufgaben des Tages) zu fester Uhrzeit.
	public var dayPlanOn = false
	public var dayPlanTime = "07:30"
	/// Hinweis auf überfällige Aufgaben, einmal täglich.
	public var overdueOn = false
	public var overdueTime = "08:00"
	public var sound = true
	/// Kalender-Filter nach ID; leer = alle Kalender.
	public var calendars: [String] = []
	/// Kategorie-Filter für Aufgaben; leer = alle Kategorien.
	public var categories: [String] = []

	public init() {}

	/// Wählbare Vorlaufzeiten in Minuten.
	public static let leadOptions = [0, 1, 5, 10, 15, 30, 60, 120, 1440]

	public func allows(calendar id: String) -> Bool {
		calendars.isEmpty || calendars.contains(id)
	}

	/// Aufgaben ohne Kategorie passen nur ohne Filter.
	public func allows(category: String?) -> Bool {
		categories.isEmpty || (category.map(categories.contains) ?? false)
	}

	// MARK: – Speichern

	private static let prefix = "hz.notify."

	public static func load(from defaults: UserDefaults = .standard) -> ReminderSettings {
		var s = ReminderSettings()
		// `bool(forKey:)` und `integer(forKey:)` verstehen auch Startargumente.
		func flag(_ key: String, _ fallback: Bool) -> Bool {
			defaults.object(forKey: prefix + key) == nil ? fallback : defaults.bool(forKey: prefix + key)
		}
		// Frühere Version: nur Terminerinnerungen, mit Ton und 15 Minuten Vorlauf.
		let legacy = defaults.bool(forKey: "hz.reminder.enabled")
		s.master = flag("master", legacy)
		s.eventsOn = flag("eventsOn", s.eventsOn)
		if defaults.object(forKey: prefix + "eventLead") != nil {
			s.eventLead = defaults.integer(forKey: prefix + "eventLead")
		} else if defaults.object(forKey: "hz.reminder.lead") != nil {
			s.eventLead = defaults.integer(forKey: "hz.reminder.lead")
		} else if legacy {
			s.eventLead = 15
		}
		s.dayPlanOn = flag("dayPlanOn", s.dayPlanOn)
		s.dayPlanTime = defaults.string(forKey: prefix + "dayPlanTime") ?? s.dayPlanTime
		s.overdueOn = flag("overdueOn", s.overdueOn)
		s.overdueTime = defaults.string(forKey: prefix + "overdueTime") ?? s.overdueTime
		s.sound = flag("sound", s.sound)
		s.calendars = defaults.stringArray(forKey: prefix + "calendars") ?? []
		s.categories = defaults.stringArray(forKey: prefix + "categories") ?? []
		return s
	}

	public func save(to defaults: UserDefaults = .standard) {
		let p = Self.prefix
		defaults.set(master, forKey: p + "master")
		defaults.set(eventsOn, forKey: p + "eventsOn")
		defaults.set(eventLead, forKey: p + "eventLead")
		defaults.set(dayPlanOn, forKey: p + "dayPlanOn")
		defaults.set(dayPlanTime, forKey: p + "dayPlanTime")
		defaults.set(overdueOn, forKey: p + "overdueOn")
		defaults.set(overdueTime, forKey: p + "overdueTime")
		defaults.set(sound, forKey: p + "sound")
		defaults.set(calendars, forKey: p + "calendars")
		defaults.set(categories, forKey: p + "categories")
	}
}
