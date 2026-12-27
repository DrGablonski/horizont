#if canImport(UIKit) && os(iOS)
import Foundation

public enum Fmt {
	/// Epoch-ms → "HH:mm" (lokal).
	public static func time(_ ms: Int) -> String {
		timeFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
	}

	/// YYYY-MM-DD → Date (Mitternacht lokal), nil bei ungültig.
	public static func dayKey(_ key: String) -> Date? {
		dayKeyFormatter.date(from: key)
	}

	public static func monthKey(_ date: Date) -> String {
		monthKeyFormatter.string(from: date)
	}

	/// „Heute“, „Morgen“ oder „Mo., 4. Jan.“.
	public static func relativeDay(_ date: Date) -> String {
		if Calendar.current.isDateInToday(date) { return "Heute" }
		if Calendar.current.isDateInTomorrow(date) { return "Morgen" }
		return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(german))
	}

	public static let german = Locale(identifier: "de_DE")

	private static let timeFormatter: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.dateFormat = "HH:mm"
		return f
	}()

	public static let dayKeyFormatter: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.timeZone = .current
		f.dateFormat = "yyyy-MM-dd"
		return f
	}()

	public static let monthKeyFormatter: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "de_DE")
		f.timeZone = .current
		f.dateFormat = "yyyy-MM"
		return f
	}()

	/// Mo–So-Wochentag-Header.
	public static let weekdayHeaders = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
}
#endif
