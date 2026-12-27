# Horizont – Hinweise für Agenten

Nur, was kein Check abdeckt. Alles Mechanische prüfen `bun run check`, `bun test`
und `bun run lint` (CI: `.forgejo/workflows/ci.yml`) – vor dem Abschluss alle drei laufen lassen.

- **Sprache:** Kommentare, UI-Texte, Fehlermeldungen und Commit-Messages auf Deutsch
  (`typ(bereich): Zusammenfassung`).
- **Eine API, viele Clients:** `/api/*` ist internes Interface von Web-App, Apple-Apps
  (`Packages/HorizontKit`) und MCP-Server (`mcp-server/`). Ändert sich ein Vertrag in
  `src/lib/types.ts`, im selben Zug anpassen: Swift-Spiegel in
  `Packages/HorizontKit/.../APIModels.swift`, den API-Mock `tests/apple/mock_server.py`
  und betroffene MCP-Tools. Swift ist lokal meist nicht installiert; geprüft wird es in
  `.github/workflows/apple-e2e.yml` – Swift-Änderungen gezielt und minimal halten.
- **Web-UI:** Die Desktop-Ansicht (ab 900 px, `src/lib/desktop`) bildet die Mac-App nach; Gestaltung und Abläufe dort gemeinsam ändern. Die mobile Ansicht darunter ist noch der alte Stand und wird später an die iPhone-App angeglichen. PRs von Dritten sind willkommen.
- **Apple-Apps:** iPhone und iPad teilen sich die Oberfläche in `Packages/HorizontKit/Sources/HorizontUI`; die Mac-App in `apple/` ist eigenständig.
- **Keine neuen Abhängigkeiten** ohne zwingenden Grund.
- **Tests statt Prosa:** Wiederkehrende Fehler als Test oder Lint-Regel festhalten, nicht als Text hier.
