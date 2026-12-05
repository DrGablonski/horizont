#!/bin/sh
# Horizont – Quellbaum auf die Headless-Variante umbauen.
#
# Wird vor `bun run build` im Headless-Docker-Build (Dockerfile-Stage
# build-headless) und im CI-Step „Headless-Build" ausgeführt. ACHTUNG: löscht
# Dateien – lokal nur in einer Kopie ausführen, nie im eigenen Checkout. Das Skript
# wechselt selbst in die Repo-Wurzel (ein Verzeichnis über sich selbst);
# es entfernt die Kalender-Webseiten aus src/routes und legt stattdessen
# die schlanke Admin-Oberfläche aus src/headless darüber
# (Konto-Setup, Login, CalDAV-Verbindungen, API-Token).
#
# Erhalten bleiben: src/routes/+layout.ts (ssr = false), src/routes/login,
# src/routes/setup, src/routes/api, src/app.css, src/lib/** (Vite bündelt
# unverwendete Komponenten ohnehin nicht) und static/.
set -eu

# Ins Repo-Wurzelverzeichnis wechseln, damit das Skript aus jedem
# Verzeichnis aufrufbar ist.
cd "$(dirname "$0")/.."

# Schutz für den Arbeits-Checkout: im Docker-Build fehlt .git (.dockerignore),
# in der CI ist CI=true gesetzt. Sonst nur mit HORIZONT_HEADLESS_FORCE=1.
if [ -e .git ] && [ -z "${CI:-}" ] && [ -z "${HORIZONT_HEADLESS_FORCE:-}" ]; then
	echo "headless.sh: verweigert – würde Routen im Git-Checkout löschen." >&2
	echo "In einer Kopie ausführen oder HORIZONT_HEADLESS_FORCE=1 setzen." >&2
	exit 1
fi

# Alle erwarteten Pfade prüfen, bevor etwas gelöscht wird – sonst würde
# eine Umbenennung still den falschen Baum bauen.
for path in \
	src/headless/+layout.svelte \
	src/headless/+page.svelte \
	src/routes/+layout.svelte \
	src/routes/+page.svelte \
	src/routes/+layout.ts \
	src/routes/archiv \
	src/routes/einstellungen \
	src/routes/fokus \
	src/routes/login \
	src/routes/setup \
	src/routes/api \
	src/app.css \
	static
do
	if [ ! -e "$path" ]; then
		echo "headless.sh: erwartet, aber nicht gefunden: $path" >&2
		exit 1
	fi
done

# Web-Seiten entfernen (Inhalte der Headless-Variante).
rm -rf \
	src/routes/+page.svelte \
	src/routes/+layout.svelte \
	src/routes/archiv \
	src/routes/einstellungen \
	src/routes/fokus

# Headless-Oberfläche über src/routes legen.
cp src/headless/+layout.svelte src/routes/+layout.svelte
cp src/headless/+page.svelte src/routes/+page.svelte

# Kopieren ist abgeschlossen – src/headless soll nicht doppelt herumliegen.
rm -rf src/headless