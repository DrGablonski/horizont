import Foundation
#if canImport(FoundationNetworking)
// Linux (swift-corelibs-foundation): URLSession liegt in FoundationNetworking.
import FoundationNetworking
#endif

/// Ein veröffentlichter Build auf GitHub (Tag `build-<N>`).
public struct UpdateRelease: Equatable, Sendable {
	public let build: Int          // N aus dem Tag
	public let title: String       // Release-Name, z. B. "Horizont 0.1.2 (117)"
	public let notes: String       // Release-Text (body), höchstens 1500 Zeichen
	public let pageURL: URL        // html_url
	public let assets: [UpdateAsset]
}

/// Eine Datei an einem GitHub-Release.
public struct UpdateAsset: Equatable, Sendable {
	public let name: String
	public let url: URL            // browser_download_url
	public let size: Int
}

/// Prüft per GitHub-API, ob ein neuerer Build als der eigene veröffentlicht
/// wurde. Läuft ohne Token; Fehler und Nicht-200-Antworten bedeuten „nichts“.
public enum UpdateCheck {
	public static let repo = "DrGablonski/horizont"
	public static var releasesURL: URL { URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=30")! }
	public static var releasesPageURL: URL { URL(string: "https://github.com/\(repo)/releases/latest")! }

	/// Build-Nummer aus "build-117" → 117, sonst nil.
	public static func buildNumber(fromTag tag: String) -> Int? {
		guard tag.hasPrefix("build-") else { return nil }
		let rest = String(tag.dropFirst("build-".count))
		// isNumber allein reicht nicht: "١٢٣" (arabische Ziffern) gilt als
		// Zahl, Int(...) aber nicht zuverlässig – deshalb nur ASCII-Ziffern.
		guard !rest.isEmpty, rest.allSatisfy({ $0.isASCII && $0.isNumber }),
		      let n = Int(rest), n > 0 else { return nil }
		return n
	}

	/// Eigene Build-Nummer aus CFBundleVersion, sonst nil.
	public static func currentBuild(bundle: Bundle = .main) -> Int? {
		guard let raw = bundle.infoDictionary?["CFBundleVersion"] else { return nil }
		if let s = raw as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
		if let n = raw as? Int { return n }
		return nil
	}

	/// Parst die JSON-Liste der GitHub-API und gibt das Release mit der
	/// höchsten Build-Nummer zurück. Ungültiges JSON oder kein gültiges
	/// Release → nil.
	public static func newest(fromJSON data: Data) -> UpdateRelease? {
		guard let releases = try? JSONDecoder().decode([GHRelease].self, from: data) else { return nil }
		var newest: UpdateRelease?
		for r in releases {
			guard !r.draft, !r.prerelease else { continue }
			guard let build = buildNumber(fromTag: r.tagName) else { continue }
			guard let pageURL = URL(string: r.htmlURL),
			      pageURL.scheme == "https", pageURL.host == "github.com" else { continue }
			if let cur = newest, cur.build >= build { continue }
			let title = (r.name?.isEmpty == false) ? r.name! : r.tagName
			let notes = String((r.body ?? "").prefix(1500))
			let assets = r.assets.compactMap { a -> UpdateAsset? in
				guard let url = URL(string: a.browserDownloadURL), url.scheme == "https",
				      let host = url.host,
				      host == "github.com" || host.hasSuffix(".githubusercontent.com") else { return nil }
				return UpdateAsset(name: a.name, url: url, size: a.size)
			}
			newest = UpdateRelease(build: build, title: title, notes: notes,
			                       pageURL: pageURL, assets: assets)
		}
		return newest
	}

	/// Ist `release` neuer als `current`? (current nil → false)
	public static func isNewer(_ release: UpdateRelease, than current: Int?) -> Bool {
		guard let current else { return false }
		return release.build > current
	}

	/// Holt die Liste von GitHub (Timeout 15 s, ohne Cache). Fehler oder
	/// Nicht-200 → nil. Bewusst die dataTask-Variante: die async-Variante
	/// `data(for:)` läuft unter Linux (FoundationNetworking) nicht zuverlässig.
	public static func fetchNewest(session: URLSession = .shared) async -> UpdateRelease? {
		var req = URLRequest(url: releasesURL)
		req.timeoutInterval = 15
		req.cachePolicy = .reloadIgnoringLocalCacheData
		req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
		let (data, response): (Data?, URLResponse?) = await withCheckedContinuation { continuation in
			session.dataTask(with: req) { data, response, _ in
				continuation.resume(returning: (data, response))
			}.resume()
		}
		guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
		return newest(fromJSON: data ?? Data())
	}

	/// Erstes Asset, dessen Name mit `prefix` beginnt und mit `suffix` endet.
	public static func asset(in release: UpdateRelease, prefix: String, suffix: String) -> UpdateAsset? {
		release.assets.first { $0.name.hasPrefix(prefix) && $0.name.hasSuffix(suffix) }
	}

	// MARK: - Antwortformat der GitHub-API

	private struct GHRelease: Decodable {
		let tagName: String
		let name: String?
		let body: String?
		let htmlURL: String
		let draft: Bool
		let prerelease: Bool
		let assets: [GHAsset]

		private enum CodingKeys: String, CodingKey {
			case tagName = "tag_name"
			case name
			case body
			case htmlURL = "html_url"
			case draft
			case prerelease
			case assets
		}
	}

	private struct GHAsset: Decodable {
		let name: String
		let browserDownloadURL: String
		let size: Int

		private enum CodingKeys: String, CodingKey {
			case name
			case browserDownloadURL = "browser_download_url"
			case size
		}
	}
}