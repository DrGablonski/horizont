import Foundation
#if canImport(FoundationNetworking)
// Linux (swift-corelibs-foundation): URLSession liegt in FoundationNetworking.
import FoundationNetworking
#endif
#if os(macOS)
import Security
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

/// Kryptografische Herausgeberprüfung für das macOS-Selbstupdate: Installiert
/// wird nur, was mit der Developer ID unseres Teams signiert und von Apple
/// notarisiert ist. Ad-hoc-Signaturen belegen keinen Herausgeber.
public enum UpdatePublisher {
	/// Apple-Team, das Horizont veröffentlicht (wie `DEVELOPMENT_TEAM`).
	public static let teamID = "2BKRSMQG7C"

	/// Code-Signing-Anforderung; nil bei Werten, die die Syntax aufbrechen könnten.
	public static func requirement(bundleID: String, teamID: String = teamID) -> String? {
		func valid(_ s: String) -> Bool {
			!s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
		}
		guard valid(bundleID), valid(teamID) else { return nil }
		return [
			"anchor apple generic",
			"identifier \"\(bundleID)\"",
			// Developer-ID-Zwischenzertifikat und Developer-ID-Application-Blatt.
			"certificate 1[field.1.2.840.113635.100.6.2.6] exists",
			"certificate leaf[field.1.2.840.113635.100.6.1.13] exists",
			"certificate leaf[subject.OU] = \"\(teamID)\"",
			"notarized",
		].joined(separator: " and ")
	}

	#if os(macOS)
	/// Prüft Signatur, Unversehrtheit (inkl. Widget-Extension) und Herausgeber.
	/// Jeder Fehler – auch „nicht prüfbar“ – ergibt false.
	public static func isTrusted(appURL: URL, bundleID: String) -> Bool {
		var code: SecStaticCode?
		var req: SecRequirement?
		guard let text = requirement(bundleID: bundleID),
		      SecStaticCodeCreateWithPath(appURL as CFURL, [], &code) == errSecSuccess,
		      SecRequirementCreateWithString(text as CFString, [], &req) == errSecSuccess,
		      let code, let req else { return false }
		let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate
			| kSecCSCheckNestedCode)
		return SecStaticCodeCheckValidity(code, flags, req) == errSecSuccess
	}
	#endif
}

/// Tausch-Skript des macOS-Selbstupdates (`sh -c script sh PID ALT NEU`).
/// NEU liegt bereits geprüft neben ALT, das Verschieben ist damit atomar;
/// schlägt etwas fehl, wird die bisherige App wiederhergestellt und gestartet.
public enum UpdateInstallScript {
	public static let script = """
	PID="$1"; OLD="$2"; NEW="$3"
	n=0
	while kill -0 "$PID" 2>/dev/null; do
	  n=$((n+1))
	  if [ "$n" -gt 300 ]; then rm -rf "$NEW"; exit 1; fi
	  sleep 0.2
	done
	BAK="$OLD.alt-$PID"
	if ! mv "$OLD" "$BAK"; then rm -rf "$NEW"; open "$OLD"; exit 1; fi
	if mv "$NEW" "$OLD"; then
	  if open "$OLD"; then rm -rf "$BAK"; exit 0; fi
	  rm -rf "$OLD"
	fi
	mv "$BAK" "$OLD" && open "$OLD"
	rm -rf "$NEW"
	exit 1
	"""
}
