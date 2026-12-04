# UI-Leitlinien (Web)

Farben, Schrift, Icons und Browser-Dialoge prüft `tests/arch/conventions.test.ts`.
Hier steht nur, was Geschmackssache bleibt:

- **Akzent (Amber, `--primary`) sparsam:** nur Primär-Aktion, Fortschritt, Fokus-Ring,
  aktiver Zustand. Hover-Flächen (`--accent`) bleiben neutral. Pro Ansicht genau eine
  Primär-Aktion, Nebenaktionen als Outline/Ghost.
- **Löschen einzelner Einträge ohne Rückfrage, mit Rückweg** („Rückgängig“-Toast).
  Rückfrage (`ConfirmDialog`) nur, wenn sich nichts zurückholen lässt (Kalender,
  Verbindung, Token ersetzen).
- **Laden:** Skelett-Karten statt Spinner; Ladeanzeigen erst nach ~250 ms.
- **Leere Zustände** haben eine Aktion, die direkt ins passende Eingabefeld führt.
- **Bewegung:** kurz und ausbremsend (≈150 ms ease-out, schließen schneller);
  `prefersReducedMotion` respektieren. Kein Konfetti o. Ä.
- Bausteine aus `src/lib/components/ui` (shadcn/bits-ui) statt eigener Varianten.
