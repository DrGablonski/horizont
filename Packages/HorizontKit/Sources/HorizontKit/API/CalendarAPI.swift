import Foundation

public struct CalendarResults: Decodable {
	public let events: [EventItem]
	public let workflows: [Workflow]
	public let truncated: Bool?
	public let error: String?
}

extension APIClient {
	public func calendarMonth(_ key: String) async throws -> ArchiveMonth {
		try await calendarRequest("month", name: "monat", value: key)
	}

	public func calendarSearch(_ query: String) async throws -> CalendarResults {
		try await calendarRequest("search", name: "q", value: query)
	}

	private func calendarRequest<T: Decodable>(_ scope: String, name: String, value: String) async throws -> T {
		var path = URLComponents()
		path.path = "/api/events"
		path.queryItems = [URLQueryItem(name: "scope", value: scope), URLQueryItem(name: name, value: value)]
		// URLSearchParams interpretiert ein unmaskiertes Plus als Leerzeichen.
		guard let url = path.string?.replacingOccurrences(of: "+", with: "%2B") else {
			throw APIError.server("Ungültige Kalenderabfrage.")
		}
		let data = try await raw(url)
		do { return try JSONDecoder().decode(T.self, from: data) }
		catch { throw APIError.decoding }
	}
}
