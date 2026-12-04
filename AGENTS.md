# Horizont – Hinweise für Agenten

Nur, was kein Check abdeckt. Alles Mechanische prüfen `bun run check`, `bun test`
und `bun run lint` (CI: `.forgejo/workflows/ci.yml`) – vor dem Abschluss alle drei laufen lassen.

- **Sprache:** Kommentare, UI-Texte, Fehlermeldungen und Commit-Messages auf Deutsch
  (`typ(bereich): Zusammenfassung`).
- **Eine API, viele Clients:** `/api/*` ist internes Interface von Web-App, Apple-Apps
  (`Packages/HorizontKit`) und MCP-Server (`mcp-server/`). Ändert sich ein Vertrag in
  `src/lib/types.ts`, die Swift-Spiegel in `Packages/HorizontKit/.../APIModels.swift`
  und betroffene MCP-Tools im selben Zug anpassen. Swift lässt sich hier nicht bauen –
  nur gezielt und minimal ändern.
- **Keine neuen Abhängigkeiten** ohne zwingenden Grund.
- **Tests statt Prosa:** Wiederkehrende Fehler als Test oder Lint-Regel festhalten, nicht als Text hier.
