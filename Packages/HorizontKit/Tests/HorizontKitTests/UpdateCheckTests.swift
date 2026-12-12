import Foundation
import XCTest
@testable import HorizontKit

/// Prüft die Update-Prüfung gegen die Release-Tags und das JSON-Format der
/// GitHub-API (siehe `UpdateCheck`).
final class UpdateCheckTests: XCTestCase {
	func testBuildNumberAusTag() {
		XCTAssertEqual(UpdateCheck.buildNumber(fromTag: "build-117"), 117)
		XCTAssertNil(UpdateCheck.buildNumber(fromTag: "build-"))
		XCTAssertNil(UpdateCheck.buildNumber(fromTag: "v1.2"))
		XCTAssertNil(UpdateCheck.buildNumber(fromTag: "build-12a"))
		XCTAssertNil(UpdateCheck.buildNumber(fromTag: "build-0"))
	}

	func testNewestWaehltHoechsteBuildnummer() throws {
		// build-200 (Draft), build-150 (Prerelease), "v0.1.0" (kein Build-Tag)
		// und build-300 (html_url auf fremdem Host) müssen ignoriert werden.
		let r = try XCTUnwrap(UpdateCheck.newest(fromJSON: Data(releasesJSON.utf8)))
		XCTAssertEqual(r.build, 117)
		XCTAssertEqual(r.title, "Horizont 0.1.2 (117)")
		XCTAssertEqual(r.notes, "Neu")
		XCTAssertEqual(r.pageURL.host, "github.com")
		// Das Asset auf evil.example.com wurde verworfen.
		XCTAssertEqual(r.assets.map(\.name), ["Horizont-macOS-0.1.2-117.zip"])
	}

	func testNewestTitelFaelltAufTagZurueck() throws {
		// build-110 hat name/body null: ohne das hoehere build-117 im Test-
		// JSON würde es gewinnen – hier nur über ein Einzel-Release prüfen.
		let json = """
		[{"tag_name":"build-110","name":null,"body":null,
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-110",
		  "draft":false,"prerelease":false,"assets":[]}]
		"""
		let r = try XCTUnwrap(UpdateCheck.newest(fromJSON: Data(json.utf8)))
		XCTAssertEqual(r.build, 110)
		XCTAssertEqual(r.title, "build-110")
		XCTAssertEqual(r.notes, "")
	}

	func testNewestBeiUngueltigemJSONUndLeererListe() {
		XCTAssertNil(UpdateCheck.newest(fromJSON: Data("kaputt".utf8)))
		XCTAssertNil(UpdateCheck.newest(fromJSON: Data("[]".utf8)))
	}

	func testIsNewer() throws {
		let release = UpdateRelease(build: 117, title: "t", notes: "",
		                            pageURL: URL(string: "https://github.com/x")!, assets: [])
		XCTAssertTrue(UpdateCheck.isNewer(release, than: 116))
		XCTAssertFalse(UpdateCheck.isNewer(release, than: 117))
		XCTAssertFalse(UpdateCheck.isNewer(release, than: 118))
		XCTAssertFalse(UpdateCheck.isNewer(release, than: nil))
	}

	func testAssetFiltertNachPraefixUndSuffix() throws {
		let r = try XCTUnwrap(UpdateCheck.newest(fromJSON: Data(releasesJSON.utf8)))
		let a = try XCTUnwrap(UpdateCheck.asset(in: r, prefix: "Horizont-macOS-", suffix: ".zip"))
		XCTAssertEqual(a.name, "Horizont-macOS-0.1.2-117.zip")
		XCTAssertEqual(a.url.host, "github.com")
		XCTAssertEqual(a.size, 200)
		XCTAssertNil(UpdateCheck.asset(in: r, prefix: "HorizontiPad-", suffix: ".ipa"))
	}

	/// Antwortformat der GitHub-API: drei gültige Builds plus Draft,
	/// Prerelease, Fremd-Tag und ein Asset von evil.example.com.
	private var releasesJSON: String {
		#"""
		[
		 {"tag_name":"build-105","name":"Horizont 0.1.1 (105)","body":"Älter",
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-105",
		  "draft":false,"prerelease":false,
		  "assets":[{"name":"Horizont-macOS-0.1.1-105.zip",
		             "browser_download_url":"https://github.com/DrGablonski/horizont/releases/download/build-105/Horizont-macOS-0.1.1-105.zip","size":100}]},
		 {"tag_name":"build-117","name":"Horizont 0.1.2 (117)","body":"Neu",
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-117",
		  "draft":false,"prerelease":false,
		  "assets":[
		   {"name":"Horizont-macOS-0.1.2-117.zip",
		    "browser_download_url":"https://github.com/DrGablonski/horizont/releases/download/build-117/Horizont-macOS-0.1.2-117.zip","size":200},
		   {"name":"bose.zip","browser_download_url":"https://evil.example.com/bose.zip","size":300}]},
		 {"tag_name":"build-110","name":null,"body":null,
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-110",
		  "draft":false,"prerelease":false,"assets":[]},
		 {"tag_name":"build-200","name":"Entwurf",
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-200",
		  "draft":true,"prerelease":false,"assets":[]},
		 {"tag_name":"build-150","name":"Vorab",
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/build-150",
		  "draft":false,"prerelease":true,"assets":[]},
		 {"tag_name":"v0.1.0","name":"Manuell",
		  "html_url":"https://github.com/DrGablonski/horizont/releases/tag/v0.1.0",
		  "draft":false,"prerelease":false,"assets":[]},
		 {"tag_name":"build-300","name":"Falscher Host",
		  "html_url":"https://evil.example.com/releases/tag/build-300",
		  "draft":false,"prerelease":false,"assets":[]}
		]
		"""#
	}
}