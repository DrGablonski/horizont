# E2E-Tests der Apple-Apps

Hermetische End-to-End-Tests für `iphone/`, `ipad/`, `apple/` (macOS) und
`Packages/HorizontKit`. Statt eines echten Horizont-Servers mit CalDAV-Backend
läuft `mock_server.py`: dieselbe JSON-API wie `src/routes/api`, alle Daten im
Speicher, keine Zugangsdaten, kein Forgejo. CI: `.github/workflows/apple-e2e.yml`.

| Datei | Zweck |
| --- | --- |
| `mock_server.py` | Mock-Server (nur Python-Standardbibliothek), Fixtures relativ zu „heute“ |
| `UITestsShared/HorizontUITestCase.swift` | Gemeinsame XCUITest-Basis (Mock-Reset, Start, Login, Warten) |
| `pick_simulator.py` | Wählt in CI den neuesten iPhone-/iPad-Simulator |
| `../../{iphone,ipad,apple}/UITests/` | Die eigentlichen UI-Tests je App |
| `../../Packages/HorizontKit/Tests/` | `swift test`: Modelle + APIClient gegen den Mock (auch unter Linux) |

## Abgedeckte Abläufe

- **Alle Apps:** Start mit Server-URL, Login über die Anmeldemaske, Aufgabe
  anlegen (Server-Aufruf wird im Mock geprüft), Wechsel zwischen den Bereichen.
- **macOS zusätzlich:** Titel in der aufgeklappten Kachel ändern (Enter speichert,
  Esc verwirft, Klick auf einen anderen Eintrag speichert und öffnet ihn).
- **iPhone und iPad** (`UITestsShared/HorizonFlowTests.swift`): Wischen und Pfeile,
  Kachel speichern/verwerfen/löschen, Abhaken mit Rückgängig, Eingabezeile und
  voller Editor, Kalender Woche/Monat, Filter, Suche, Workflows samt Schritten,
  Einstellungen (Kalenderquellen, Kalender, Kategorien), neuer Termin mit Ort,
  Serie und anderem Kalender, Server nicht erreichbar, falsches Passwort,
  Mitteilungen (einrichten, antippen, geplante Zustellung bei beendeter App;
  die Erlaubnisfrage bestätigt der Test selbst).
- **iPhone zusätzlich:** „Fehler melden“-Blatt öffnen und absenden
  (Regression: Absturz beim Öffnen, behoben in 90fe594).
- **iPad zusätzlich:** quer drei Spalten, hochkant untereinander.

## Lokal ausführen (Mac)

```sh
python3 tests/apple/mock_server.py --port 8765 &   # Mock starten
cd iphone && xcodegen generate
xcodebuild test -project HorizontiPhone.xcodeproj -scheme HorizontiPhone \
  -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO
```

`ipad/` und `apple/` (Destination `platform=macOS`) genauso. Die Tests nutzen
`http://127.0.0.1:8765`; eine andere Adresse per
`TEST_RUNNER_HORIZONT_MOCK_URL=…` vor `xcodebuild` setzen.

HorizontKit (Mac oder Linux):

```sh
cd Packages/HorizontKit && HORIZONT_MOCK_URL=http://127.0.0.1:8765 swift test
```

## Wie die Apps in den Testmodus kommen

- `-HZUITestReset` (nur Debug-Builds, `Support/UITestSupport.swift`): löscht
  beim Start Keychain-Zugangsdaten, UserDefaults und Cookies.
- `-serverURL <url>` überschreibt die gespeicherte Server-URL (Argument-Domain
  der UserDefaults). `GET /api/auth/me` des Mocks bestätigt jede Session, die App
  startet also direkt in der Hauptansicht. Ohne das Argument erscheint die
  Anmeldemaske (Benutzer `demo`, Passwort `demo`).
- `-HZUITestOpenEntry <Eintrags-ID>` (iPhone/iPad, Debug) verhält sich wie eine
  angetippte Terminerinnerung.
- Test-Steuerung des Mocks: `POST /__reset` (Fixtures zurücksetzen),
  `POST /__fail` (bis zum nächsten Reset antworten alle API-Aufrufe außer der
  Anmeldung mit 503), `GET /__requests` (Protokoll der schreibenden API-Aufrufe).

## xtool (iPhone-Build unter Linux)

`iphone/Package.swift` + `iphone/xtool.yml` beschreiben die iPhone-App zusätzlich
als SwiftPM-Paket für [xtool](https://xtool.sh). Damit baut die CI die App unter
Linux zu einer unsignierten IPA (ohne Widget-Extension und Asset-Katalog). Für
das nötige Darwin-SDK packt ein macOS-Job die benötigten Teile seines Xcode.app
(`Xcode.xip` gibt es nur mit Apple-ID-Anmeldung); der Linux-Job baut daraus
mit `xtool sdk install --slim <Xcode.app>` das SDK.
UI-Tests im Simulator kann xtool nicht ausführen – die laufen auf macOS-Runnern.

Lokal unter Linux (mit installiertem Darwin-SDK, siehe `xtool setup`):

```sh
cd iphone && xtool dev build --ipa
```
