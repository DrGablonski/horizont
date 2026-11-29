import Foundation

/// Anbindung ans private Forgejo für „Fehler melden“.
///
/// Die Apps sprechen **direkt** mit der Forgejo-Instanz (Issue anlegen,
/// Screenshot als Anhang), unabhängig vom Horizont-Server — so funktioniert
/// die Meldung auch, wenn der Kalender-Server gerade steht oder kein Login
/// mehr möglich ist. Der Zugriffsschlüssel ist bewusst einkompiliert:
/// Instanz und Repo sind privat, der Schlüssel hat nur Schreibrecht auf
/// Issues/Repo (Scope `write:issue,write:repository`).
public enum FeedbackConfig {
	static let baseURL = "https://git.home.gho.mom"
	static let repo = "Gabriel/horizont"
	static let token = "4ddc481a6f5e8a43dbeb2448a026f72c0d4d40ad"
}

/// Reicht eine Fehlermeldung als Forgejo-Issue (Label „bug“) mit optionalem
/// Bildanhang ein. Der Label-Id-Puffer lebt pro App-Lauf.
public enum FeedbackClient {
	private static var bugLabelId: Int?

	public struct Issue: Sendable {
		public let index: Int
		public let url: String
	}

	public enum FeedbackError: LocalizedError {
		case http(String)
		case network(String)
		public var errorDescription: String? {
			switch self {
			case .http(let msg): return msg
			case .network(let msg): return "Forgejo nicht erreichbar: \(msg)"
			}
		}
	}

	/// Erste nicht-leere Zeile als Issue-Titel (max. 70 Zeichen).
	static func deriveTitle(_ text: String) -> String {
		let line = text
			.split(separator: "\n", omittingEmptySubsequences: false)
			.map { $0.trimmingCharacters(in: .whitespaces) }
			.first { !$0.isEmpty } ?? ""
		if line.isEmpty { return "Bugreport aus der App" }
		return line.count > 70 ? String(line.prefix(69)) + "…" : line
	}

	/// Metadaten-Fußzeile aus dem Kontext-Wörterbuch (App, Version, Gerät, …).
	static func metaFooter(_ context: [String: String]) -> String {
		var parts: [String] = []
		let app = [context["app"], context["version"]].compactMap { $0 }.joined(separator: " ")
		if !app.isEmpty { parts.append("App: \(app)") }
		let device = [context["device"], context["os"]].compactMap { $0 }.joined(separator: ", ")
		if !device.isEmpty { parts.append("Gerät: \(device)") }
		if let server = context["server"] { parts.append("Server: \(server)") }
		if let time = context["time"] { parts.append("Gemeldet: \(time)") }
		guard !parts.isEmpty else { return "" }
		return "\n\n---\n" + parts.map { "*\($0)*" }.joined(separator: "\n") + "\n"
	}

	public static func submit(text: String, context: [String: String], screenshot: Data?) async throws -> Issue {
		let body = text + metaFooter(context)
		var labels: [Int] = []
		if let id = try? await bugLabel() { labels = [id] }
		let issue = try await createIssue(title: deriveTitle(text), body: body, labels: labels)
		if let screenshot {
			// Ein fehlender Anhang darf die Meldung nicht scheitern lassen.
			_ = try? await uploadAttachment(issueIndex: issue.index, data: screenshot)
		}
		return issue
	}

	// MARK: – Forgejo-Aufrufe

	private static func request(_ path: String, method: String, body: Data? = nil,
	                            contentType: String? = nil) async throws -> Data {
		guard let url = URL(string: FeedbackConfig.baseURL + path) else {
			throw FeedbackError.http("Ungültige Forgejo-URL.")
		}
		var req = URLRequest(url: url)
		req.httpMethod = method
		req.timeoutInterval = 60
		req.setValue("token \(FeedbackConfig.token)", forHTTPHeaderField: "Authorization")
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
		req.httpBody = body
		let data: Data
		let response: URLResponse
		do {
			(data, response) = try await URLSession.shared.data(for: req)
		} catch {
			throw FeedbackError.network(error.localizedDescription)
		}
		guard let http = response as? HTTPURLResponse else {
			throw FeedbackError.network("Ungültige Antwort.")
		}
		guard (200...299).contains(http.statusCode) else {
			var msg = "HTTP \(http.statusCode)"
			if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			   let m = obj["message"] as? String {
				msg = m
			}
			throw FeedbackError.http(msg)
		}
		return data
	}

	/// Id des Labels „bug“, bei Bedarf neu angelegt (Forgejo-Feld: „name“).
	private static func bugLabel() async throws -> Int {
		if let bugLabelId { return bugLabelId }
		let data = try await request("/api/v1/repos/\(FeedbackConfig.repo)/labels?limit=50", method: "GET")
		let labels = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
		if let found = labels.first(where: { ($0["name"] as? String)?.lowercased() == "bug" }),
		   let id = found["id"] as? Int {
			bugLabelId = id
			return id
		}
		let payload = try JSONSerialization.data(withJSONObject: ["name": "bug", "color": "#d73a4a"])
		let created = try await request("/api/v1/repos/\(FeedbackConfig.repo)/labels", method: "POST",
		                          body: payload, contentType: "application/json")
		guard let label = try? JSONSerialization.jsonObject(with: created) as? [String: Any],
		      let id = label["id"] as? Int else {
			throw FeedbackError.http("Label konnte nicht angelegt werden.")
		}
		bugLabelId = id
		return id
	}

	private static func createIssue(title: String, body: String, labels: [Int]) async throws -> Issue {
		let payload = try JSONSerialization.data(withJSONObject: ["title": title, "body": body, "labels": labels])
		let data = try await request("/api/v1/repos/\(FeedbackConfig.repo)/issues", method: "POST",
		                       body: payload, contentType: "application/json")
		guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		      let number = obj["number"] as? Int,
		      let htmlURL = obj["html_url"] as? String else {
			throw FeedbackError.http("Unerwartete Antwort beim Anlegen des Issues.")
		}
		return Issue(index: number, url: htmlURL)
	}

	private static func uploadAttachment(issueIndex: Int, data imageData: Data) async throws {
		let boundary = "horizont-\(UUID().uuidString)"
		var body = Data()
		body.append(Data("--\(boundary)\r\n".utf8))
		body.append(Data("Content-Disposition: form-data; name=\"attachment\"; filename=\"screenshot.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
		body.append(imageData)
		body.append(Data("\r\n--\(boundary)--\r\n".utf8))
		let escaped = "screenshot.jpg".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "screenshot.jpg"
		_ = try await request("/api/v1/repos/\(FeedbackConfig.repo)/issues/\(issueIndex)/assets?name=\(escaped)",
		                method: "POST", body: body, contentType: "multipart/form-data; boundary=\(boundary)")
	}
}
