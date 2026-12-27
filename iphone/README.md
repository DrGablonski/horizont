# Horizont – iPhone

Native iPhone-App (SwiftUI, iOS 17+) – eigenständiger Zweig neben `apple/` (macOS)
und `ipad/` (iPad). Nur iPhone (`TARGETED_DEVICE_FAMILY: "1"`), inkl. Widgets.

## Bau & Installation

Voraussetzungen: XcodeGen (`brew install xcodegen`), ein iPhone per Kabel,
Apple-ID mit Personal Team in Xcode → Settings → Accounts (Team `2BKRSMQG7C`).

```sh
xcodegen generate                      # erzeugt HorizontiPhone.xcodeproj
xcodebuild -project HorizontiPhone.xcodeproj -scheme HorizontiPhone \
  -destination 'id=<UDID>' -configuration Debug \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM=2BKRSMQG7C build
xcrun devicectl device install app --device <UDID> \
  build/DD/Build/Products/Debug-iphoneos/HorizontiPhone.app
```

Erster Start auf dem Gerät: Einstellungen → Allgemein → VPN & Geräteverwaltung →
Entwicklungsteam vertrauen.

## Wichtig

- **Personal Team (kostenlos):** App läuft 7 Tage, danach neu bauen & installieren.
- **Bundle-ID:** `de.hott.horizont.iphone`, App Group `group.de.hott.horizont.iphone`
  (bewusst getrennt von `ipad/` – beide Apps können parallel installiert sein).
- **Geteilter Code:** Oberfläche (Startseite, Kalender, Workflows, Dialoge,
  Design) liegt in `HorizontUI`, API-Modelle und Client in `HorizontKit`, beides
  in `Packages/HorizontKit` und gemeinsam mit `ipad/`. In `iphone/Sources`
  bleiben Anmeldung, Datenhaltung (`AppStore`), Einstellungen und Plattform-Teile.
- Server erreichbar? App braucht LAN oder NetBird-Tunnel zur Server-URL.

## Bedienung

- Keine Tab-Leiste: „Horizont · Kalender · Workflows“ stehen oben, daneben
  Filter, Suche und Einstellungen; unten liegt die Eingabezeile.
- Waagerecht wischen blättert Zeiträume, Wochen/Monate oder Workflows.
- Antippen klappt einen Eintrag zum Bearbeiten auf; Antippen daneben speichert.
- Lange drücken auf eine Zeile: Abhaken, Bearbeiten, Löschen.

## Widgets

Die Widget-Quellen liegen im gemeinsamen Ordner `../widgets` (geteilt mit
`ipad/` und `apple/`). Die Extension `HorizontWidgets` bietet die Widgets
„Heute", „Aufgaben", „Workflow" und „Demnächst"; zusätzlich eine
Live-Aktivität für Workflows („Fokus starten" auf Sperrbildschirm und
Dynamic Island).

## Tests

E2E-UI-Tests (XCUITest, Ziel `*UITests`, Ordner `UITests/`) laufen gegen den
Mock-Server aus `tests/apple/` – Details und Befehle in `tests/apple/README.md`.

Zusätzlich lässt sich die App mit [xtool](https://xtool.sh) per SwiftPM bauen
(`Package.swift`, `xtool.yml`), auch unter Linux: `xtool dev build --ipa`.
