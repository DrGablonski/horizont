# Horizont – native Apple-App

SwiftUI-Client für den selbst gehosteten [Horizont](../README.md)-Kalender.
Er nutzt ausschließlich die REST-API (`/api/*`) des Horizont-Servers — CalDAV
bleibt komplett serverseitig.

Natives **macOS**-Ziel (Sonoma, Apple Silicon); iPad und iPhone haben eigene
Projekte (`ipad/`, `iphone/`). API-Modelle und -Client teilen sich alle drei Apps
über das SPM-Paket `Packages/HorizontKit`.

## Aufbau

`project.yml` (XcodeGen) ist die einzige Projektquelle; die `.xcodeproj` ist
**nicht** eingecheckt — sie wird lokal generiert.

## Auf dem Mac bauen

Voraussetzung: Xcode 15+ (Sonoma) und [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
cd horizont/apple
xcodegen generate
open Horizont.xcodeproj
```

Dann in Xcode:
1. Ziel **Horizont** + Destination **My Mac** wählen
2. Target → Signing & Capabilities: Team = dein persönliches Apple-ID-Team
3. **Run** (⌘R)

Ohne Developer-Account läuft die App lokal (persönliches Signing, 7 Tage gültig).

## Auth

Login wie im Web (Session-Cookie). Benutzername/Passwort liegen in der
**Keychain**; die App loggt sich nach Server-Neustart automatisch neu ein.
Der API-Token (`/api/token`, Bearer) wird von der App bewusst **nicht**
angerührt — ein POST darauf würde den bestehenden MCP-Token ersetzen.

## Server-Erreichbarkeit

Die App akzeptiert HTTP (ATS-Ausnahme in `Info.plist`) — praktisch fürs LAN.
Sobald der Server hinter Reverse Proxy mit gültigem TLS hängt, kann die
Ausnahme wieder raus. Unterwegs: NetBird-Tunnel zum Hausnetz nutzen.

## Mehrere Kalender & Zusatz-Server

Die App bildet die Mehrkalender-Funktionen des Servers ab:

- **Einstellungen → CalDAV**: Anbieter-Vorlagen als Chips (iCloud, Google,
  Fastmail, Nextcloud, Radicale, Baïkal) füllen URL und Benutzerfeld
  voraus; in Anlage- und Bearbeitungsformular wählt man die Rolle
  („Primär (Hauptkalender)" oder Zusatz). Die erste Verbindung wird
  automatisch Hauptkalender; hochgestuft wird nur über das Bearbeiten einer
  anderen Verbindung — Absteufen der aktuellen ist absichtlich gesperrt.
- **Einstellungen → Kalender**: pro Verbindung gruppierte Liste mit Rollen-Badge
  (Haupt-/Zusatzkalender). Pro Kalender: Color-Picker, Schalter „Sichtbar"
  und „Beschreibbar" (lokaler Schreibschutz), „Als Standard", Umbenennen
  (PROPPATCH, sonst lokal) und Löschen — der interne Workflow-Kalender und
  der letzte beschreibbare Hauptkalender sind geschützt. „Neuer Kalender"
  legt per `MKCALENDAR` einen echten Kalender auf dem Server an; lehnt der
  Server ab (bei iCloud oft 403), zeigt die App die Fehlermeldung.
- **Timeline**: Kalender-Chips über der Liste (ab zwei Kalendern) — Farb-Punkt
  + Name, ausgeblendete abgeblendet/durchgestrichen. Antippen blendet den
  Kalender aus bzw. wieder ein; die Präferenz liegt serverseitig und gilt
  damit auch für Web-UI und iPad.

Termine/Aufgaben aller sichtbaren Kalender erscheinen in Timeline und Archiv;
Workflows nutzen ausschließlich Kalender der Hauptverbindung.

## Widgets

Die Widget-Quellen liegen im gemeinsamen Ordner `../widgets` (geteilt mit
`iphone/` und `ipad/`). Die Extension `HorizontWidgets`
(`de.hott.horizont.widgets`) zeigt den laufenden Workflow in der Menüleiste.
Die App teilt ihren Snapshot über die App Group `2BKRSMQG7C.de.hott.horizont`
mit der Extension.

## Tests

E2E-UI-Tests (XCUITest, Ziel `*UITests`, Ordner `UITests/`) laufen gegen den
Mock-Server aus `tests/apple/` – Details und Befehle in `tests/apple/README.md`.
