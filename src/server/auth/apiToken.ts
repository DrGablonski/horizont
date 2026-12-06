// Per-User API-Token (Maschinen-Auth für /api/*, z. B. für externe Tools/MCP):
// Der Token wird einmal erzeugt und im UI angezeigt, danach nur noch als
// scrypt-Hash gespeichert (SHA-256-Digest als schneller Lookup-Key).
//
// Persistenz: DATA_DIR/users/<id>/api-token.json (atomares Schreiben).
// Bei User-Löschung verschwindet die Datei mit dem User-Verzeichnis.

import { createHash, randomBytes, scrypt, scryptSync, timingSafeEqual } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, renameSync, existsSync, unlinkSync } from 'node:fs';
import { rename as renameAsync, writeFile as writeFileAsync } from 'node:fs/promises';
import { join } from 'node:path';
import { DATA_DIR } from '$server/lib/constants';
import { getUserById, listUsers, publicUser } from '$server/auth/userStore';
import type { ApiTokenView, AppUser } from '$lib/types';

const SALT_BYTES = 16;
const KEY_BYTES = 64;
const SCRYPT_OPTS = { N: 16384, r: 8, p: 1 };
const TOKEN_PREFIX = 'hz_';
const MIN_TOKEN_LEN = TOKEN_PREFIX.length + 64;
/** lastUsedAt wird höchstens so häufig neu geschrieben (vermeidet Schreib-Churn). */
const LAST_USED_MIN_INTERVAL_MS = 5 * 60 * 1000;

interface TokenFile {
	version: 1;
	digest: string; // sha256 hex des Klartext-Tokens (Lookup)
	salt: string; // hex
	hash: string; // scrypt hex
	createdAt: number;
	lastUsedAt: number | null;
}

function tokenPath(userId: string): string {
	const dir = join(DATA_DIR, 'users', userId);
	mkdirSync(dir, { recursive: true });
	return join(dir, 'api-token.json');
}

function readToken(userId: string): TokenFile | null {
	const p = tokenPath(userId);
	if (!existsSync(p)) return null;
	try {
		const raw = JSON.parse(readFileSync(p, 'utf8')) as Partial<TokenFile>;
		if (
			typeof raw?.digest !== 'string' ||
			typeof raw.salt !== 'string' ||
			typeof raw.hash !== 'string' ||
			typeof raw.createdAt !== 'number'
		) {
			return null;
		}
		return raw as TokenFile;
	} catch {
		return null;
	}
}

function writeTokenAtomic(userId: string, data: TokenFile): void {
	const p = tokenPath(userId);
	const tmp = `${p}.tmp`;
	writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
	renameSync(tmp, p);
}

/**
 * Fire-and-forget-Variante für den Hot-Pfad (lastUsedAt): blockiert die
 * Antwort nicht; Fehler werden bewusst verworfen — der Wert wird beim
 * nächsten Request einfach nochmal versucht (selbstheilend).
 */
function writeTokenAtomicAsync(userId: string, data: TokenFile): void {
	const p = tokenPath(userId);
	const tmp = `${p}.tmp`;
	writeFileAsync(tmp, JSON.stringify(data, null, 2), 'utf8')
		.then(() => renameAsync(tmp, p))
		.catch(() => {
			/* Best-Effort. */
		});
}

/** scrypt (sync) — nur für seltene Pfade (Token-Erzeugung). */
function scryptOf(token: string, saltHex: string): string {
	return scryptSync(token, saltHex, KEY_BYTES, SCRYPT_OPTS).toString('hex');
}

/** scrypt (async) — auf dem Hot-Pfad (Bearer-Verifikation), damit der Event-Loop frei bleibt. */
function scryptOfAsync(token: string, saltHex: string): Promise<string> {
	return new Promise((resolve, reject) => {
		scrypt(token, saltHex, KEY_BYTES, SCRYPT_OPTS, (err, key) => {
			if (err) reject(err);
			else resolve(key.toString('hex'));
		});
	});
}

/**
 * Erzeugt einen neuen Token (ersetzt einen vorhandenen) und liefert ihn
 * einmalig im Klartext zurück.
 */
export function generateApiToken(userId: string): { token: string; createdAt: number } {
	const token = `${TOKEN_PREFIX}${randomBytes(32).toString('hex')}`;
	const salt = randomBytes(SALT_BYTES).toString('hex');
	const createdAt = Date.now();
	writeTokenAtomic(userId, {
		version: 1,
		digest: createHash('sha256').update(token).digest('hex'),
		salt,
		hash: scryptOf(token, salt),
		createdAt,
		lastUsedAt: null
	});
	return { token, createdAt };
}

/** Lehnt den Token ab (no-op, wenn keiner vorhanden ist). */
export function revokeApiToken(userId: string): void {
	const p = tokenPath(userId);
	if (!existsSync(p)) return;
	try {
		unlinkSync(p);
	} catch {
		// Best-Effort.
	}
}

export function getApiTokenView(userId: string): ApiTokenView {
	const t = readToken(userId);
	return {
		hasToken: Boolean(t),
		createdAt: t?.createdAt ?? null,
		lastUsedAt: t?.lastUsedAt ?? null
	};
}

/**
 * Cache bereits verifizierter Tokens: sha256-Digest → { userId, hash }.
 * Gespeichert wird nie der Klartext-Token. Der Eintrag wird beim nächsten
 * Aufruf gegen die Token-Datei geprüft (readToken + User-Existenz), damit
 * Revoke/Regenerate/User-Löschung sofort wirken — auch wenn eine andere
 * Instanz die Datei ändert. Ungültige Tokens werden nie gecacht.
 */
const verifiedCache = new Map<string, { userId: string; hash: string }>();
/** Obergrenze: bei Überlauf alles verwerfen (Einträge sind billig). */
const VERIFIED_CACHE_MAX = 50;

/**
 * Löst einen Bearer-Token in einen User auf.
 *
 * Ablauf: SHA-256-Digest (billig) über alle User-Dateien vergleichen,
 * scrypt-Verifikation (async — blockiert den Event-Loop nicht) nur beim
 * Digest-Treffer; die letzten-Nutzung wird gedrosselt und nicht-blockierend
 * nachgetragen. Bereits verifizierte Tokens überspringen scrypt (der
 * ~38-ms-Posten pro Request) und werden trotzdem gegen die Datei geprüft.
 */
export async function resolveApiTokenUser(token: string): Promise<AppUser | null> {
	if (typeof token !== 'string' || token.length < MIN_TOKEN_LEN || !token.startsWith(TOKEN_PREFIX)) {
		return null;
	}
	const digest = createHash('sha256').update(token).digest('hex');

	// Schneller Pfad: bekannter, einmal verifizierter Token. Die Token-Datei
	// wird trotzdem gelesen (11-us-Klasse), damit Widerruf sofort wirkt.
	const hit = verifiedCache.get(digest);
	if (hit) {
		const t = readToken(hit.userId);
		const u = t && t.digest === digest && t.hash === hit.hash ? getUserById(hit.userId) : null;
		if (t && u) {
			const now = Date.now();
			if (t.lastUsedAt == null || now - t.lastUsedAt >= LAST_USED_MIN_INTERVAL_MS) {
				t.lastUsedAt = now;
				// Nicht blockierend: die Antwort soll nicht auf die Festplatte warten.
				writeTokenAtomicAsync(u.id, t);
			}
			return publicUser(u);
		}
		// Datei weg/anders (Revoke, Regenerate, User-Löschung) → Eintrag verwerfen.
		verifiedCache.delete(digest);
	}

	for (const u of listUsers()) {
		const t = readToken(u.id);
		if (!t || t.digest !== digest) continue;
		const a = Buffer.from(await scryptOfAsync(token, t.salt), 'hex');
		const b = Buffer.from(t.hash, 'hex');
		if (a.length !== b.length || !timingSafeEqual(a, b)) continue;
		// Erfolg cachen (nie ungültige Tokens).
		if (verifiedCache.size >= VERIFIED_CACHE_MAX) verifiedCache.clear();
		verifiedCache.set(digest, { userId: u.id, hash: t.hash });
		const now = Date.now();
		if (t.lastUsedAt == null || now - t.lastUsedAt >= LAST_USED_MIN_INTERVAL_MS) {
			t.lastUsedAt = now;
			// Nicht blockierend: die Antwort soll nicht auf die Festplatte warten.
			writeTokenAtomicAsync(u.id, t);
		}
		return publicUser(u);
	}
	return null;
}
