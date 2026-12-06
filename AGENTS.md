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
- **Web-UI nicht mehr gepflegt:** Kalender-Oberfläche (`src/routes/{archiv,fokus,einstellungen}`, Timeline-Startseite) bekommt keine neuen Features/Bugfixes – nur auf Anfrage oder bei API-Vertragsänderungen so weit anpassen, dass `check`/`test` grün bleiben. Gepflegt werden API und Headless-Admin (`src/headless`). PRs von Dritten sind willkommen.
- **Keine neuen Abhängigkeiten** ohne zwingenden Grund.
- **Tests statt Prosa:** Wiederkehrende Fehler als Test oder Lint-Regel festhalten, nicht als Text hier.
