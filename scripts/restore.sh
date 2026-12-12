#!/bin/sh
# Horizont — Restore: spielt ein Backup-Tar (scripts/backup.sh) wieder in
# das Compose-Volume zurück. Absichtlich mehrstufig sicher:
#
#   1. interaktive Bestätigung (HORIZONT_RESTORE_YES=1 überspringt sie)
#   2. Container stoppen
#   3. Sicherheits-Backup des aktuellen Stands neben das Archiv legen
#      (<Archiv>.pre-restore-<Zeitstempel>.tar.gz)
#   4. Volume leeren und das Backup einspielen
#   5. Container neu starten
#
# Aufruf:  scripts/restore.sh <horizont-data-….tar.gz>
# Env:     HORIZONT_CONTAINER    Container-Name (Default: horizont)
#          HORIZONT_RESTORE_YES=1 keine Rückfrage stellen
set -eu

CONTAINER="${HORIZONT_CONTAINER:-horizont}"
ARCHIVE="${1:-}"

if [ -z "$ARCHIVE" ]; then
	echo "Aufruf: scripts/restore.sh <horizont-data-….tar.gz>" >&2
	exit 1
fi
if [ ! -f "$ARCHIVE" ]; then
	echo "restore: Datei nicht gefunden: $ARCHIVE" >&2
	exit 1
fi
if ! docker inspect "$CONTAINER" >/dev/null 2>&1; then
	echo "restore: Container '$CONTAINER' nicht gefunden — läuft Horizont?" >&2
	exit 1
fi

VOLUME="$(docker inspect "$CONTAINER" \
	--format '{{range .Mounts}}{{if eq .Destination "/app/data"}}{{.Source}}{{end}}{{end}}')"
if [ -z "$VOLUME" ]; then
	echo "restore: kein Mount mit Ziel /app/data am Container '$CONTAINER'." >&2
	exit 1
fi

ARCHIVE_DIR="$(cd "$(dirname "$ARCHIVE")" && pwd)"
ARCHIVE_NAME="$(basename "$ARCHIVE")"

if [ "${HORIZONT_RESTORE_YES:-}" != "1" ]; then
	printf 'Restore %s → Volume %s? Der Container wird gestoppt und das Volume geleert. [j/N] ' \
		"$ARCHIVE_NAME" "$VOLUME"
	read -r ANSWER
	case "$ANSWER" in
		j|J|ja|JA|y|Y) ;;
		*) echo "abgebrochen."; exit 0 ;;
	esac
fi

docker stop "$CONTAINER" >/dev/null

# Sicherheits-Backup des aktuellen Stands — nur wenn das Volume nicht leer ist.
if docker run --rm -v "$VOLUME":/data alpine sh -c '[ -n "$(ls -A /data 2>/dev/null)" ]'; then
	SAFE="$ARCHIVE_DIR/$ARCHIVE_NAME.pre-restore-$(date +%F-%H%M%S).tar.gz"
	docker run --rm \
		-v "$VOLUME":/data:ro \
		-v "$ARCHIVE_DIR":/backup \
		alpine tar czf "/backup/$(basename "$SAFE")" -C /data .
	echo "restore: Sicherheits-Backup geschrieben: $(basename "$SAFE")"
fi

# Volume leeren und Backup einspielen.
docker run --rm \
	-v "$VOLUME":/data \
	-v "$ARCHIVE_DIR":/backup:ro \
	alpine sh -c '
		rm -rf /data/* /data/.[!.]* /data/..?* 2>/dev/null || true
		tar xzf "/backup/$1" -C /data
	' _ "$ARCHIVE_NAME"

docker start "$CONTAINER" >/dev/null

echo "restore: fertig — $CONTAINER läuft wieder mit dem Stand vom $ARCHIVE_NAME."