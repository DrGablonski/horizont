# Horizont – zwei Build-Ziele aus einem Branch:
#
#   docker build --target web      →  Web-App + API   (nicht mehr gepflegt)
#   docker build --target headless →  API + kleine Admin-Oberfläche (Standard)
#                                     (Setup, Login, CalDAV, API-Token)
#
# In docker-compose: docker-compose.yml (headless) bzw. docker-compose.web.yml (web).

# ── Stage 1: Build (Abhängigkeiten, gemeinsam gecacht) ─────────────────────
FROM oven/bun:1 AS build
WORKDIR /app

# Dependencies first (Docker layer cache)
COPY package.json bun.lock* ./
RUN bun install --frozen-lockfile

COPY . .

# ── Stage 2a: Web-Build (alles wie im Repo) ────────────────────────────────
FROM build AS build-web
RUN bun run build
RUN bun install --production --frozen-lockfile

# ── Stage 2b: Headless-Build (API + kleine Admin-Oberfläche) ───────────────
# scripts/headless.sh ersetzt die Kalender-Webseiten durch die schlanke
# Admin-Seite (Konto anlegen, Anmelden, CalDAV-Verbindungen, API-Token).
# behält u. a.: src/server/**, src/routes/api/**, hooks, src/lib/**
FROM build AS build-headless
RUN sh scripts/headless.sh && \
    bun run build && \
    bun install --production --frozen-lockfile

# ── Stage 3: Runtime Web ────────────────────────────────────────────────────
FROM node:22-alpine AS web
WORKDIR /app

ENV NODE_ENV=production \
    TZ=Europe/Berlin \
    HOST=0.0.0.0 \
    PORT=3000 \
    DATA_DIR=/app/data

COPY --from=build-web /app/package.json ./package.json
COPY --from=build-web /app/node_modules ./node_modules
COPY --from=build-web /app/build ./build

# Persistierte Daten (Workflows + CalDAV-Einstellungen)
RUN mkdir -p /app/data
VOLUME /app/data

EXPOSE 3000

CMD ["node", "build/index.js"]

# ── Stage 4: Runtime Headless (API + Admin-Oberfläche, schlankeres Image) ──
FROM node:22-alpine AS headless
WORKDIR /app

ENV NODE_ENV=production \
    TZ=Europe/Berlin \
    HOST=0.0.0.0 \
    PORT=3000 \
    DATA_DIR=/app/data

COPY --from=build-headless /app/package.json ./package.json
COPY --from=build-headless /app/node_modules ./node_modules
COPY --from=build-headless /app/build ./build

RUN mkdir -p /app/data
VOLUME /app/data

EXPOSE 3000

CMD ["node", "build/index.js"]
