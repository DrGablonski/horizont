#!/bin/sh
# Holt regelmäßig main, baut site/ bei neuem Commit und tauscht das Ergebnis
# atomar nach /srv/html (von nginx ausgeliefert). Fehlgeschlagene Commits
# werden nicht erneut gebaut.
set -u
REPO=https://github.com/DrGablonski/horizont.git
INTERVALL=${INTERVALL:-300}

while true; do
	if [ ! -d /work/repo/.git ]; then
		rm -rf /work/repo
		git clone --quiet --depth 1 --branch main "$REPO" /work/repo || { sleep 60; continue; }
	fi
	if git -C /work/repo fetch --quiet --depth 1 origin main; then
		rev=$(git -C /work/repo rev-parse FETCH_HEAD)
		if [ "$rev" != "$(cat /srv/rev 2>/dev/null)" ] && [ "$rev" != "$(cat /work/failed 2>/dev/null)" ]; then
			git -C /work/repo reset --quiet --hard FETCH_HEAD
			if (cd /work/repo/site && bun install --frozen-lockfile && bun run build); then
				rm -rf /srv/next /srv/old
				cp -a /work/repo/site/dist /srv/next
				[ -d /srv/html ] && mv /srv/html /srv/old
				mv /srv/next /srv/html
				echo "$rev" > /srv/rev
				echo "Website gebaut: $rev"
			else
				echo "$rev" > /work/failed
				echo "Build fehlgeschlagen: $rev" >&2
			fi
		fi
	fi
	sleep "$INTERVALL"
done
