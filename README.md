# Horizont

**Website & Doku:** [horizont.lab.ga-hott.de](https://horizont.lab.ga-hott.de)

Minimalistischer, selbst hostbarer Kalender für **genau einen Benutzer** — mit
drei zusammenklappbaren Zeiträumen — **Vergangenheit**, **Jetzt** und
**Zukunft** — plus einem **Workflow/Fokus-Modus** für sequenzielle
Aufgabenlisten. Deine Termine kommen aus **CalDAV**-Backends (Radicale, Baïkal,
iCal, Nextcloud, …). Alle CalDAV-Verbindungen gehören dem Benutzer und sind
vollständig verwaltbar (anlegen, bearbeiten, testen, löschen).

Alles lebt in **einem Branch (`main`)**: Server, Web-App und die nativen
Apple-Apps (`apple/` = macOS, `ipad/` = iPadOS + Widgets, jeweils eigener
Code-Ordner). Beim **Docker-Build** entscheidest du, welche Variante du hostest:

| Variante | Start | Was läuft |
| -------- | ----- | --------- |
| **Headless (API + Admin-Seite)** (Standard) | `docker compose up -d --build` | `/api/*` + kleine Admin-Oberfläche (Konto, CalDAV, API-Token) — für Mac-/iOS-Apps und MCP |
| **Web-App + API** (nicht mehr gepflegt) | `docker compose -f docker-compose.web.yml up -d --build` | komplette Web-UI + API |

> ### Status der Web-UI: nicht mehr gepflegt
>
> Die Kalender-Oberfläche im Browser (Timeline, Archiv, Fokus, Einstellungen)
> ist **kein Standard** mehr und wird **nicht weiterentwickelt**: keine neuen
> Funktionen, keine Bugfixes durch den Maintainer. Der unterstützte Weg sind die
> nativen Apple-Apps (macOS, iPad, iPhone) und MCP auf Basis der API.
>
> Die Web-UI bleibt im Repo und ist weiter nutzbar – z. B. für Android oder
> Linux. **Pull Requests sind willkommen** und werden angenommen; wer etwas
> verbessern will, muss es aber selbst umsetzen. Gepflegt werden weiterhin die
> API (`/api/*`) und die Headless-Admin-Seite.

Der Headless-Build ersetzt die Kalender-UI *vor* dem Build durch die
Admin-Seite (Logik in [`scripts/headless.sh`](scripts/headless.sh)) — das
fertige Image enthält keine Timeline/Archiv/Fokus-Oberfläche, wohl aber
Konto-Setup, Login, CalDAV-Verwaltung und API-Token im Browser. Die API
(Login, Workflows, CalDAV-Verwaltung, Token) ist in beiden Varianten
identisch; deshalb kann die Mac-App oder MCP auch mit einer Web-Instanz
verbunden werden.

---

## Headless: ersten Benutzer anlegen

Öffne im Browser <http://localhost:8917> — die Ersteinrichtung (`/setup`)
legt den Benutzer an. Danach führt die Startseite durch die restliche
Einrichtung (**geführte Ersteinrichtung** mit Fortschrittsanzeige):

1. **Server-Adresse für Geräte** — die Adresse, die in die Apple-Apps und in
   den MCP-Server (`HORIZONT_URL`) eingetragen wird. Statt `localhost` zeigt
   sie eine Geräte-taugliche Adresse (LAN-IP) — mit **QR-Code** zum Scannen
   und Kopieren-Knopf.
2. **Kalender verbinden** — CalDAV-Verbindung anlegen und direkt dort mit
   **Verbindung testen** prüfen.
3. **API-Token erzeugen** — für Apps/MCP (`HORIZONT_TOKEN`).

> **Docker im Bridge-Modus:** der Container sieht die LAN-IP des Hosts nicht
> (nur `172.x`). Dann `HORIZONT_SERVER_URL=http://<Host-IP>:8917` in der
> `.env` neben der `docker-compose.yml` setzen und den Stack neu starten —
> die Admin-Seite zeigt dann die korrekte Geräte-Adresse.

Alternative per curl (nur möglich, solange noch kein Benutzer existiert),
danach Mac-App oder MCP verbinden:

```bash
curl -X POST http://localhost:8917/api/auth/setup \
  -H 'Content-Type: application/json' \
  -d '{"username":"ich", "password":"…"}'
```

CalDAV-Verbindungen lassen sich danach auf der Admin-Seite oder in einer
der Apps (Einstellungen → CalDAV) anlegen.

## Native macOS-App (`apple/`)

SwiftUI-Client auf derselben API — egal ob Web- oder Headless-Instanz (Headless ist Standard).
Bauanleitung im [`apple/README.md`](apple/README.md).

## Native iPadOS-App + Widgets (`ipad/`)

Eigenständiges XcodeGen-Projekt (iPad, iOS 17+) mit „Heute“-Widgets (Home-Screen +
Sperrbildschirm) und Gesten (Wischen = Erledigen). Eigener Code-Ordner, getrennt
von `apple/`. Bauanleitung im [`ipad/README.md`](ipad/README.md).

### Updates

Jeder erfolgreiche Build auf `main` veröffentlicht ein GitHub-Release
`build-<N>` (N = Build-Nummer) mit der Mac-Zip und beiden IPAs – Quelle für
die Update-Prüfung der Apps (`.github/workflows/apple.yml`).

- **macOS**: prüft alle 6 Stunden automatisch (abschaltbar in
  Einstellungen → Konto → Info) und installiert nach Bestätigung selbst
  (Zip laden, entpacken, App ersetzen, Neustart). Voraussetzung: der
  App-Ordner muss schreibbar sein, z. B. `/Applications`.
- **iPhone/iPad**: zeigen in den Einstellungen einen Hinweis mit Link auf die
  Release-Seite; installiert wird per AltStore, SideStore oder Sideloadly.

---

## Mehrere Kalender & Zusatz-Server

Neben der **Hauptverbindung** (`primary`) lassen sich beliebige weitere
CalDAV-Server als **Zusatzverbindungen** (`secondary`) anbinden — z. B. ein
zweiter Nextcloud-Account oder ein Familienkalender auf einem eigenen Server:

- **Rollen**: Timeline und Archiv zeigen die Termine *aller* Kalender.
  Workflows schreiben und suchen jedoch **nur** in Kalendern der
  Hauptverbindung; Zusatzkalender sind anzeigbar und optional beschreibbar,
  aber niemals Workflow-Ziel.
- **Kalender verwalten** (Mac-/iPad-App → Einstellungen → Kalender; die
  REST-API steht jedem Client offen, eine Web-UI-Seite fehlt noch): neue
  Kalender per `MKCALENDAR` direkt auf dem Server der Verbindung anlegen,
  umbenennen, Farbe setzen, ausblenden,
  Schreibschutz setzen/entfernen, einen Kalender als **Standard** markieren
  und Kalender löschen — der interne Workflow-Kalender und der letzte
  beschreibbare Kalender der Hauptverbindung sind geschützt.
- **Präferenzen** (Farbe, Sichtbarkeit, Schreibschutz, Standard, lokaler Name)
  speichert Horizont selbst, nicht auf dem CalDAV-Server — andere
  Kalender-Clients sehen sie nicht. Ausgeblendete Kalender erscheinen in keiner
  Ansicht und keinem Client.

**Anbieter-Vorlagen** (`GET /api/settings/presets`, in Mac- und iPad-App
vorausgefüllt):

| Anbieter | Hinweis |
| -------- | ------- |
| iCloud | Apple-ID + **app-spezifisches Passwort** (appleid.apple.com); Kalender-Anlage ist bei Apple oft untersagt (403) |
| Google Calendar | **kein** CalDAV mit Passwort (nur OAuth2) → nicht direkt verbindbar; die Vorlage zeigt nur den Hinweis |
| Fastmail | App-Passwort statt regulärem Passwort; Kalender-Anlage funktioniert |
| Nextcloud, Radicale, Baïkal | normale CalDAV-Server, Kalender-Anlage funktioniert |

---

## Funktionen

- **Ein Benutzer pro Instanz**
  - Login/Logout mit Session-Cookie (in-memory — bei Neustart alle Sessions
    beendet), scrypt-gehashte Passwörter.
  - **Erstes-Setup**: solange kein Benutzer existiert, legt `POST /api/auth/setup`
    den Benutzer an (die Seite `/setup` gibt es in beiden Varianten — Web-App
    und Headless-Server). Danach ist der Endpunkt geschlossen.
- **Arbeits-Modell: drei Zeiträume** *(Darstellung in Web-UI/Mac-App)*
  - *Vergangenheit*: die letzten 14 Tage
  - *Jetzt*: heute + 2 Tage (Heute, Morgen, Übermorgen)
  - *Zukunft*: die nächsten 30 Tage
  - Jeder Abschnitt ist zusammenklappbar und zeigt Tage + Termine.
- **Archiv**: alle Einträge älter als zwei Wochen (bis zu 365 Tage zurück) —
  API-seitig abrufbar, in der Web-App als Monatsgrid (Mo–So) mit
  Tagesdetails pro Tag (`?monat=YYYY-MM` teilbar).
- **Workflows**: benutzerdefinierte, sequenzielle Aufgaben-Checklisten
  (serverseitig, für alle Clients gleich).
  - Fortschrittsanzeige, Aktiver-Schritt-Betonung, „Als Nächstes"-Vorschau.
  - **Fokus-Modus**: ablenkungsfreie Vollansicht mit nur dem aktuellen Schritt
    (Web-UI: `/fokus/<id>`; Mac-App: eigener View).
  - Schrittfortschritt wird sofort gespeichert.
- **CalDAV-Anbindung**: beliebig viele Verbindungen als Haupt- oder
  Zusatzverbindung (→ *Mehrere Kalender & Zusatz-Server*), vollständig
  editierbar/löschbar, Verbindungstest mit Kalender-Liste, Anbieter-Vorlagen,
  Kalender mit Farbe, Sichtbarkeit und Schreibschutz.
- **Dunkel-/Hellmodus** in der Web-UI (klassenbasiert, folgt dem System).

## Tech-Stack

SvelteKit (Svelte 5, client-gerenderte SPA) + shadcn-svelte/Tailwind, Bun, ical.js,
adapter-node, Docker.

---

## Zeitfenster (Konfiguration)

Die Längen von Vergangenheit, Jetzt, Zukunft und Archiv stehen zentral in
[`src/server/lib/constants.ts`](src/server/lib/constants.ts).

---

## Schnellstart (Docker)

Voraussetzungen: Docker + Docker Compose.

```bash
# Im Repo-Verzeichnis:
docker compose up -d --build
# Mit Kalender-Web-UI (nicht mehr gepflegt, z. B. für Android):
# docker compose -f docker-compose.web.yml up -d --build
```

Die App läuft danach unter <http://localhost:8917>.

### Deployment mit Dockge (Self-Hosted-Server)

Auf dem Server liegt das Repo als Git-Clone in `/root/horizont`. Dockge
verwaltet den Stack über einen Symlink: `/opt/stacks/horizont -> /root/horizont`
(Dockge folgt Symlinks beim Scannen des Stack-Verzeichnisses).

**Update nach Code-Änderungen** (Dockge selbst hat keinen Build-Button):

```bash
cd /root/horizont
git pull
docker compose build   # baut das Image `horizont-headless` (Build-Target `headless`)
```

Danach in Dockge für den Stack `horizont` auf **Deploy** klicken – das
erzeugt den Container mit dem neuen Image neu.

> **Falle:** `docker build -t horizont .` baut zwar den richtigen Inhalt
> (Default-Target ist `headless`), aber den falschen **Tag** — die
> `docker-compose.yml` erwartet das Image `horizont-headless`. Der Tag
> `horizont` wird beim Deploy nie verwendet, und der Container läuft mit dem
> alten Image weiter.

- **Erstes Starten**: <http://localhost:3000/setup> ist öffentlich (nur solange
  kein Benutzer existiert) und legt den Benutzer an. Bestehende Daten aus einer
  alten Installation (`data/settings.json`) werden automatisch als Verbindung
  übernommen; die Datei wird zu `settings.json.legacy` archiviert.
- Port ändern: in [`docker-compose.yml`](docker-compose.yml) unter `ports`
  (z. B. `"8080:3000"`).
- Alle Daten werden im Volume `horizont-data` unter `/app/data` persistiert:
  `users.json` (der Account), `users/<id>/` (Verbindungen, Workflows).
- **Backup & Restore:** Das Volume enthält Account, CalDAV-Zugangsdaten,
  API-Token und Benutzereinstellungen — die Kalendereinträge selbst liegen
  auf dem CalDAV-Server, nicht im Volume. Ein regelmäßiges Sichern genügt:

  ```bash
  scripts/backup.sh     # → backups/horizont-data-<Datum-Uhrzeit>.tar.gz
  scripts/restore.sh backups/horizont-data-<Datum-Uhrzeit>.tar.gz
  ```

  Beide Skripte ermitteln das **tatsächliche** Compose-Volume über den
  laufenden Container `horizont` (der Mount unter `/app/data`). Das ist
  wichtig: Compose prefixt den Volume-Namen mit dem Projektnamen
  (`<Projekt>_horizont-data`) — dieser hängt vom Stack-Verzeichnis ab, ein
  festgeschriebener Name `horizont-data` trifft es nur im Glücksfall.
  Der Restore ist absichtlich mehrstufig sicher: Container stoppen →
  **Sicherheits-Backup des aktuellen Stands** (`<Archiv>.pre-restore-…`) →
  Volume leeren → Backup einspielen → Container neu starten. Vor dem
  Leeren wird interaktiv bestätigt (`HORIZONT_RESTORE_YES=1` überspringt).
- Zum Löschen: `docker compose down -v`.

> **Proxmox:** am einfachsten über eine Container-Template-VM mit Docker oder ein
> LXC-Container mit Docker installiert. Dann exakt die drei Befehle von oben.

---

## API-Token (Basis der externen Integration)

Externe Tools greifen **nur über den MCP-Server** (nächste Sektion) auf
Horizont zu. Dafür erzeugt der Benutzer in
**Einstellungen → „API-Token (für externe Zugriffe)“** einen persönlichen Token.
Der Token wird einmalig im Klartext angezeigt und serverseitig nur
scrypt-gehasht gespeichert (SHA-256-Digest als Lookup-Key). Ablehnen/Ersetzen
jederzeit in derselben Sektion.

Interner Aufruf des MCP-Servers: `Authorization: Bearer <token>` gegen die
`/api`-Endpunkte — die Endpunkte selbst sind internes Implementierungsdetail,
kein öffentliches Interface.

---

## MCP-Server (für OpenCode & Co.)

[`mcp-server/`](mcp-server/) ist ein kleiner MCP-Server (Node.js, stdio), der die
`/api`-Endpunkte mit dem API-Token adressiert und als Tools exponiert — z. B.
für OpenCode (→ `horizont_*`-Tools):

| Tool | Wirkung |
| --- | --- |
| `check_connection` | URL + Token prüfen (zeigt User, CalDAV-Status) |
| `calendars` | Kalender auflisten — inkl. `isDefault`, `writable`, Komponenten (`calendarId`-Quelle) |
| `connections` | CalDAV-Verbindungen auflisten (`connectionId` für `create_calendar`) |
| `events` | Termine lesen: `main`, `month&monat=YYYY-MM` (frei navigierbarer Monat), `archive&monat=YYYY-MM`, `search&q=…` (Volltext über Termine, Aufgaben und Workflows) |
| `create_event` / `update_event` / `delete_event` | Termine anlegen (`calendarId` optional → Standardkalender; `recurrence=daily\|weekly\|monthly\|yearly` für Serien) / ändern (Voll-Update; bei Serien `occurrenceMs` = startMs des geänderten Vorkommens) / löschen |
| `create_calendar` / `update_calendar` / `delete_calendar` | Kalender anlegen (MKCALENDAR), umbenennen/färben/ausblenden/Schreibschutz/als Standard setzen, löschen |
| `tasks` / `create_task` / `update_task` / `complete_task` / `delete_task` | Aufgaben lesen / anlegen (`calendarId` optional) / ändern / abhaken / löschen |
| `categories` | Task-Kategorien (Namen für `create_task`/`update_task`) |
| `workflows` … `reset_workflow` | Checklisten-Workflows (inkl. Einzelschritte) |

> **Bestätigung destruktiver Aktionen:** `delete_event`, `delete_task`,
> `delete_calendar`, `delete_workflow` und `delete_workflow_step` lehnen ohne
> `confirm=true` ab — der MCP-Client soll den User vorher fragen.
> `delete_calendar` verlangt zusätzlich den exakten Kalendernamen (Server-
> Bestätigung).
>
> **Serien:** `create_event` mit `recurrence` erzeugt eine Terminserie (das
> Ergebnis trägt `recurring=true`). Ein einzelnes Vorkommen ändert sich über
> `update_event` mit `occurrenceMs`; ohne ihn lehnt der Server ab (409).
> `delete_event` auf einen Serientermin trifft die komplette Serie.

### MCP-Server aktualisieren

Nach `git pull` im Repo:

```bash
cd mcp-server
bun install        # Abhängigkeiten aktualisieren (nur bei Änderungen nötig)
bun run smoke      # Smoke-Test gegen die Mock-API
```

Danach den MCP-Client (OpenCode, Claude Code, …) neu starten, damit das neue
`index.mjs` geladen wird.

### Einbindung in OpenCode

```sh
cd mcp-server && bun install        # einmalig
opencode mcp add horizont --global \
  --env HORIZONT_URL=http://HOST:8917 \
  -- node /pfad/zu/horizont/mcp-server/index.mjs
```

Danach tauchen die Tools als `horizont_calendars`, `horizont_create_event` usw. auf.

**Token** — der Server liest in dieser Reihenfolge:
1. Umgebungsvariable `HORIZONT_TOKEN`
2. Datei `~/.config/horizont/token` (eine Zeile, `chmod 600`)

Token erzeugen: Horizont → **Einstellungen → „API-Token (für externe Zugriffe)“ → Erzeugen**
(einmalig im Klartext angezeigt). Bei Token-Ersetzung einfach die Datei neu befüllen.

`HORIZONT_TOKEN_FILE` kann den Dateipfad überschreiben; `HORIZONT_URL`
defaultet auf `http://localhost:8917`. Test: `bun run smoke` in `mcp-server/`
(läuft gegen eine Mock-API).

Daneben lässt sich die **Tasks-Benachrichtigung** (Webhook, Einstellungen)
koppeln: Horizont POSTet die offenen Aufgaben mit den gewählten **Kategorien**
(verwaltbar in den Einstellungen, Name + Farbe; gespeichert im CalDAV-Feld
`CATEGORIES`; Standard: „Schule") an eine frei wählbare Webhook-Adresse —
z. B. an einen Chat-Bot, einen Benachrichtigungsdienst oder einen
Assistenz-Server, der daraufhin über den MCP-Server Tasks abhaken oder
Termine anlegen kann.

Die **Automatisierung** ist konfigurierbar:

| Modus | Verhalten |
| --- | --- |
| Nur manuell | keine Automatik — Senden nur über den Button „Jetzt senden" (`POST /api/notify/send`) |
| Täglich | einmal täglich um die eingestellte Uhrzeit |
| Wöchentlich | einmal pro Woche am gewählten Wochentag um die eingestellte Uhrzeit |
| Alle N Stunden | alle 1–23 Stunden (Abstand ab dem letzten Versand) |

„Jetzt senden" funktioniert immer — unabhängig vom Modus — und verschickt
die aktuellen offenen Tasks mit derselben Nachrichtenkomposition wie der
automatische Job.

---

## CalDAV einrichten

1. Logge dich ein und öffne <`/einstellungen`>.
2. **CalDAV-Quelle anlegen**: URL + Benutzername + Passwort frei anlegbar,
   editierbar, löschbar (z. B. eigener iCloud- oder Nextcloud-Account).
   **Rolle** (Hauptverbindung = Workflows + Standardziele, sonst
   Zusatzverbindung) und **Anbieter-Vorlagen** (`/api/settings/presets`)
   sind über die API und in der Mac-/iPad-App wählbar/vorausgefüllt — die
   Web-UI bildet beides noch nicht ab.
3. **Verbindung testen** zeigt die gefundenen Kalender, **bevor** du speicherst.

> Passwörter bleiben gespeichert: ein leeres Passwort-Feld beim Speichern
> bedeutet „beibehalten", sofern bereits eines hinterlegt ist.

---

## Lokale Entwicklung

```bash
bun install        # dependencies
bun run dev        # Dev-Server (http://localhost:5173)
bun run check      # svelte-check
bun test           # Tests (inkl. Architektur-Regeln unter tests/arch)
bun run lint       # Biome
bun run build      # produktiver Build nach ./build
```

Die CI (`.forgejo/workflows/ci.yml`) führt check, test und lint aus; Runner-Setup:
[`docs/forgejo-runner.md`](docs/forgejo-runner.md). Die REST-Endpunkte unter `/api`
(`src/routes/api/`) sind internes Interface der Apps und des MCP-Servers; ohne Login
erreichbar sind nur die in [`src/server/lib/publicApi.ts`](src/server/lib/publicApi.ts).

- Daten werden lokal in `./data` abgelegt (überschreibbar via `DATA_DIR`).
- Für ein sauberes Testen: `rm -rf data` löscht Account, Workflows + Einstellungen.
- Ohne `data/users.json` ist `/setup` öffentlich (First-Run).

### Umgebungsvariablen

| Variable       | Default                   | Bedeutung                                        |
| -------------- | ------------------------- | ------------------------------------------------ |
| `DATA_DIR`     | `./data`                  | Verzeichnis für persistierte Daten               |
| `PORT`         | `3000`                    | Port des produktiven Servers                      |
| `HOST`         | `0.0.0.0`                 | Bind-Adresse                                     |
| `TZ`           | (System)                  | Timezone (Docker: `Europe/Berlin`)               |
| `FORGEJO_TOKEN`| (leer ⇒ Feedback deakt.)  | Forgejo-Zugriffsschlüssel für „Fehler melden“    |
| `FORGEJO_URL`  | `https://git.home.gho.mom`| Forgejo-Instanz für Feedback-Issues              |
| `FORGEJO_REPO` | `Gabriel/horizont`        | Repo, in das Feedback-Issues angelegt werden     |
| `HORIZONT_SERVER_URL` | (leer ⇒ LAN-IP-Autoerkennung) | Geräte-Adresse für die Admin-Seite (QR-Code); im Docker-Bridge-Modus auf `http://<Host-IP>:8917` setzen |

---

## Fehler melden aus der App (Feedback → Forgejo)

Die iPhone-App (`iphone/`) hat einen schwebenden „Fehler melden“-Button
(frei platzierbar, an den Rand wischen = ausblenden; geht auch über
Einstellungen → App → „Fehler melden“). Beschreibung + optionaler Screenshot
gehen als `POST /api/feedback` an den Server; der legt daraus ein
Forgejo-Issue mit Label `bug` an und hängt das Bild als Anhang hoch.
App-Version, iOS, Geräte-Kennung, Server und Zeit werden automatisch
angehängt. Antwort der App: Link auf das fertige Issue.

**Einrichtung:** in Forgejo unter *Einstellungen → Anwendungen* einen
Zugriffsschlüssel mit Repo-Schreibrechten auf das Ziel-Repo erzeugen und
dem Container mitgeben (`.env` neben der Compose-Datei genügt):

```dotenv
FORGEJO_TOKEN=…
# optional abweichend:
FORGEJO_URL=https://git.home.gho.mom
FORGEJO_REPO=Gabriel/horizont
```

Ohne `FORGEJO_TOKEN` antwortet `/api/feedback` mit 503 — die Apps zeigen
dann „Feedback ist auf dem Server nicht eingerichtet“. Der Endpunkt ist
bewusst **ohne Login** erreichbar (damit auch ein Login-Bug meldbar ist) und
deshalb pro IP bzw. Benutzer zeitlich begrenzt. Der Label `bug` wird beim
ersten Meldedurchlauf automatisch angelegt.

---

## Datenschutz

- Es wird **nicht** mit einer eigenen Cloud kommuniziert: nur mit deinen
  CalDAV-Servern und lokal.
- Benutzer- und Verbindungsdaten liegen ausschließlich in `DATA_DIR`.
- Keine Analytics, keine Tracking-Pixel, keine externen Fonts zur Laufzeit
  (Inter wird lokal via `@fontsource-variable/inter` gebündelt).

## Lizenz

MIT
