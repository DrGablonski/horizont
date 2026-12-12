#!/bin/sh
# Horizont — Volume-Backup: tar't das tatsächliche Compose-Volume mit den
# Daten unter /app/data in eine datierte Datei.
#
# Das Volume heißt bei Docker Compose automatisch <Projekt>_horizont-data;
# der Projektname hängt vom Stack-Verzeichnis ab. Verlässlich ist deshalb
# die Abfrage am laufenden Container: sein Mount mit Ziel /app/data ist das
# gesuchte Volume (funktioniert auch bei Bind-Mounts).
#
# Aufruf:  scripts/backup.sh [Zielverzeichnis]   (Default: ./backups)
# Env:     HORIZONT_CONTAINER  Container-Name (Default: horizont)
set -eu

CONTAINER="${HORIZONT_CONTAINER:-horizont}"

if ! docker inspect "$CONTAINER" >/dev/null 2>&1; then
	echo "backup: Container '$CONTAINER' nicht gefunden — läuft Horizont?" >&2
	exit 1
fi

VOLUME="$(docker inspect "$CONTAINER" \
	--format '{{range .Mounts}}{{if eq .Destination "/app/data"}}{{.Source}}{{end}}{{end}}')"
if [ -z "$VOLUME" ]; then
	echo "backup: kein Mount mit Ziel /app/data am Container '$CONTAINER'." >&2
	exit 1
fi

TARGET_DIR="${1:-./backups}"
mkdir -p "$TARGET_DIR"
NAME="horizont-data-$(date +%F-%H%M%S).tar.gz"

docker run --rm \
	-v "$VOLUME":/data:ro \
	-v "$(cd "$TARGET_DIR" && pwd)":/backup \
	alpine tar czf "/backup/$NAME" -C /data .

echo "backup: $VOLUME → $TARGET_DIR/$NAME ($(du -h "$TARGET_DIR/$NAME" | cut -f1))"