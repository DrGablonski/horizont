# Horizont – native iPadOS-App

SwiftUI-Client für den selbst gehosteten [Horizont](../README.md)-Kalender — Phase 2
neben der macOS-App (`apple/`). Nutzt dieselbe REST-API (`/api/*`), CalDAV bleibt
serverseitig.

```
ipad/
├── project.yml          ← XcodeGen-Definition (App + Widget-Extension)
├── Support/             ← Info.plist/Entitlements (werden von XcodeGen geschrieben)
├── Resources/           ← Assets (AppIcon iOS, BrandIcon)
└── Sources/
    ├── State/ Views/ Support/   ← App-Code (API/Modelle: Packages/HorizontKit)
    ├── HorizontApp.swift    ← iPad-Scene (ohne MenuBarExtra)
    └── RootView.swift       ← Auth-Gate + PadMainView
```

Die Widget-Quellen liegen im gemeinsamen Ordner `../widgets`.

Eigenständiger Ordner — `apple/` (macOS) und `ipad/` (iPadOS) sind getrennte
Projekte. Ausgangspunkt war der Mac-Code. Das gemeinsame Design von iPhone und
iPad (Farben, Schrift, Bausteine, aufgeklappte Kachel) liegt im Paket
`HorizontUI` in `Packages/HorizontKit`.

## Auf dem Mac bauen

Voraussetzung: Xcode 15+ und [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd horizont/ipad
xcodegen generate
open HorizontiPad.xcodeproj
```

1. Ziel **HorizontiPad** + Destination z. B. *iPad Pro 13" (iPadOS 17+)* wählen
2. Signing: Team = dein persönliches Apple-ID-Team (für App **und** Widget-Target)
3. **Run** (⌘R) — oder direkt auf ein angeschlossenes iPad (Entwicklermodus an)

Ohne Developer-Account läuft alles auf dem Simulator; auf echtem iPad gilt das
7-Tage-Self-Signing.

## Bedienung

Aufbau wie am Mac: oben „Horizont · Kalender · Workflows“ samt Filter, Suche und
Einstellungen, keine Seitenleiste. Die Startseite zeigt quer drei Spalten,
hochkant untereinander.

- Waagerecht wischen blättert Zeiträume, Wochen/Monate oder Workflows.
- Antippen klappt einen Eintrag zum Bearbeiten auf; Antippen daneben speichert.
- Lange drücken auf eine Zeile: Abhaken, Bearbeiten, Löschen.
- Ziehen aktualisiert. Mit Tastatur: ⌘1–3 Bereiche, ⌘F Suche, ⌘N Aufgabe,
  ⇧⌘N Termin, ⌃⌘N Workflow, ⌘R Aktualisieren.

## Mehrere Kalender & Zusatz-Server

- **Einstellungen → Kalenderquellen**: je Verbindung ein Abschnitt mit Menü
  (Testen, Bearbeiten, Hauptverbindung, Neuer Kalender, Löschen); je Kalender
  Farbe, Stern für den Standardkalender, „Sichtbar“/„Beschreibbar“, Umbenennen
  und Löschen (Bestätigung = exakter Name).
- **Filter** (oben rechts): blendet Kalender nur auf diesem Gerät aus der Ansicht.
  „Sichtbar“ in den Einstellungen gilt serverseitig für alle Clients.

Workflows bleiben auf Kalender der Hauptverbindung beschränkt.

## Widgets

Die Widget-Quellen liegen im gemeinsamen Ordner `../widgets` (geteilt mit
`iphone/` und `apple/`). Die Extension `HorizontWidgets` bietet die Widgets
„Heute", „Aufgaben", „Workflow" und „Demnächst"; zusätzlich eine
Live-Aktivität für Workflows („Fokus starten" auf Sperrbildschirm und
Dynamic Island).

Technik: Die App schreibt nach jedem Daten-Laden einen JSON-Snapshot in den
App-Group-Container (`group.de.hott.horizont.ipad`) und triggert
`WidgetCenter.reloadAllTimelines()`. Widgets brauchen dadurch **kein eigenes
Login** und funktionieren auch offline (mit letztem Stand + Zeitstempel).
Nach Server-Neustart einmal die App öffnen, dann sind die Widgets wieder frisch.

Auch die Darstellung (System/Hell/Dunkel) wird über die App-Group-Defaults geteilt.

## Hinweise

- HTTP-ATS-Ausnahme wie am Mac (LAN/NetBird). Für unterwegs NetBird nicht
  vergessen — iOS kann keinen permanenten Hintergrundtunnel wie macOS.
- Die App ruft den API-Token (`/api/token`) bewusst nicht auf (MCP-Token bleibt erhalten).

## Tests

E2E-UI-Tests (XCUITest, Ziel `*UITests`, Ordner `UITests/`) laufen gegen den
Mock-Server aus `tests/apple/` – Details und Befehle in `tests/apple/README.md`.
