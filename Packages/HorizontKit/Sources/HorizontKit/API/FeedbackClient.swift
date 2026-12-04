import Foundation
#if canImport(FoundationNetworking)
// Linux (swift-corelibs-foundation): URLSession liegt in FoundationNetworking.
import FoundationNetworking
#endif

/// „Fehler melden“: schickt die Meldung an `POST /api/feedback` des
/// Horizont-Servers. Der Server legt daraus ein Forgejo-Issue (Label „bug“)
/// mit optionalem Screenshot an.
///
/// Der Forgejo-Zugangsschlüssel liegt nur auf dem Server (`FORGEJO_TOKEN`),
/// nie in der App. Der Endpunkt funktioniert auch ohne Anmeldung (z. B. vom
/// Login-Screen aus), dann aber mit strengerem Limit und kleineren Bildern.
public enum FeedbackClient {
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
			case .network(let msg): return "Server nicht erreichbar: \(msg)"
			}
		}
	}

	private struct Response: Decodable {
		let ok: Bool?
		let url: String?
		let index: Int?
		let error: String?
	}

	/// Sendet die Meldung an den Horizont-Server unter `serverURL`.
	/// Ein vorhandenes Session-Cookie (gemeinsamer Cookie-Storage) wird
	/// automatisch mitgeschickt.
	public static func submit(serverURL: URL, text: String, context: [String: String],
	                          screenshot: Data?) async throws -> Issue {
		let url = serverURL.appendingPathComponent("api").appendingPathComponent("feedback")
		// JSON statt multipart: SvelteKit lehnt Formular-POSTs ohne passenden
		// Origin-Header als Cross-Site ab, und native Apps senden keinen Origin.
		var payload: [String: Any] = ["description": text, "context": context]
		if let screenshot { payload["screenshot"] = screenshot.base64EncodedString() }

		var req = URLRequest(url: url)
		req.httpMethod = "POST"
		req.timeoutInterval = 60
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		req.setValue("application/json", forHTTPHeaderField: "Content-Type")
		req.httpBody = try JSONSerialization.data(withJSONObject: payload)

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
		let decoded = try? JSONDecoder().decode(Response.self, from: data)
		guard (200...299).contains(http.statusCode),
		      let issueURL = decoded?.url, let index = decoded?.index else {
			throw FeedbackError.http(decoded?.error ?? "HTTP \(http.statusCode)")
		}
		return Issue(index: index, url: issueURL)
	}
}
