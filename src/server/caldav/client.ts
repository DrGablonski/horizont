// CalDAV-Client: PROPFIND (Discovery + Kalender-Liste) und REPORT (Events).
// XML wird namespace-frei geparst; ics-Blöcke werden per Regex aus der rohen
// Antwort gezogen (weder valides XML noch CDATA zuverlässig).

import { createHash } from 'node:crypto';
import { XMLParser } from 'fast-xml-parser';
import Ical from 'ical.js';
import type { CalDavCalendar, CalDavSettings } from '$lib/types';
import { DAV_TIMEOUT_MS, WORKFLOWS_CALENDAR } from '$server/lib/constants';
import { guardedFetch } from '$server/lib/urlGuard';

// ── Fehler-Typ ────────────────────────────────────────────────────────────

export class CalDavError extends Error {
	constructor(public status: number, message: string) {
		super(message);
		this.name = 'CalDavError';
	}
}

// ── Deterministische Farbpaletten (8 Farben) ─────────────────────────────
export const PALETTE: string[] = [
	'#2563eb', // blue
	'#dc2626', // red
	'#16a34a', // green
	'#9333ea', // purple
	'#ea580c', // orange
	'#0d9488', // teal
	'#db2777', // pink
	'#7c3aed' // violet
];

// ── XML-Helfer ────────────────────────────────────────────────────────────

// Entfernt Namespace-Präfixe von Tag-Namen (Attribute bleiben unangetastet).
function stripNs(xml: string): string {
	return xml.replace(/<\/?([a-zA-Z][\w]*):([a-zA-Z][\w]*)/g, (m, _a, b) => {
		const slash = m.startsWith('</') ? '</' : '<';
		return `${slash}${b}`;
	});
}

const parser = new XMLParser({
	ignoreAttributes: false,
	attributeNamePrefix: '@_',
	isArray: () => true,
	trimValues: true
});

function parseXml(xml: string): any {
	return parser.parse(stripNs(xml));
}

/** Tritt rekursiv in einen geparsten Baum ein und sammelt alle Werte unter `key`. */
function collect(node: any, key: string): any[] {
	const out: any[] = [];
	if (node == null || typeof node !== 'object') return out;
	if (Array.isArray(node)) {
		for (const n of node) out.push(...collect(n, key));
		return out;
	}
	for (const k of Object.keys(node)) {
		const v = (node as Record<string, any>)[k];
		if (k === key) {
			if (Array.isArray(v)) out.push(...v);
			else out.push(v);
		}
		if (v != null && typeof v === 'object') out.push(...collect(v, key));
	}
	return out;
}

/** Extrahiert Textinhalt aus einem geparsten Knoten (#text / #cdata / text). */
function textOf(node: any): string | undefined {
	if (node == null) return undefined;
	if (typeof node === 'string') return node;
	if (typeof node === 'number') return String(node);
	if (Array.isArray(node)) {
		for (const n of node) {
			const t = textOf(n);
			if (t != null && t !== '') return t;
		}
		return undefined;
	}
	if (typeof node === 'object') {
		const o = node as Record<string, any>;
		if (o['#text'] != null) return String(o['#text']);
		if (o['#cdata'] != null) return String(o['#cdata']);
		if (o['text'] != null) return String(o['text']);
	}
	return undefined;
}

/** escaped Text für die Einfügung in XML-Knoten (Anzeigenamen usw.). */
function escapeXml(s: string): string {
	return s
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;')
		.replace(/'/g, '&apos;');
}

function decodeXmlEntities(s: string): string {
	return s
		.replace(/&lt;/g, '<')
		.replace(/&gt;/g, '>')
		.replace(/&quot;/g, '"')
		.replace(/&apos;/g, "'")
		.replace(/&amp;/g, '&');
}

// ── HTTP ──────────────────────────────────────────────────────────────────

interface DavResponse {
	status: number;
	text: string;
	headers: Record<string, string>;
}

async function davRequest(
	settings: CalDavSettings,
	url: string,
	method: string,
	body: string,
	extraHeaders: Record<string, string> = {},
	timeoutMs: number = DAV_TIMEOUT_MS
): Promise<DavResponse> {
	// Zugangsdaten normalisieren: Leading/Trailing-Whitespace erzeugt sonst 401.
	const token = Buffer.from(`${settings.username.trim()}:${settings.password.trim()}`).toString('base64');
	const controller = new AbortController();
	const timer = setTimeout(() => controller.abort(), timeoutMs);
	try {
		// guardedFetch: SSRF-Schutz (nur http(s), keine internen/gesperrten
		// Ziele, Redirect-Zwischenstufen werden ebenfalls geprüft).
		const res = await guardedFetch(url, 'CalDAV-Server', {
			method,
			headers: {
				Authorization: `Basic ${token}`,
				'Content-Type': 'application/xml; charset=utf-8',
				...extraHeaders
			},
			body: body || undefined,
			signal: controller.signal
		});
		const text = await res.text();
		const headers: Record<string, string> = {};
		res.headers.forEach((v, k) => {
			headers[k.toLowerCase()] = v;
		});
		return { status: res.status, text, headers };
	} finally {
		clearTimeout(timer);
	}
}

/** Zugangsdaten vom CalDAV-Server abgelehnt (Status 401 bzw. 403). */
export class CalDavAuthError extends CalDavError {
	constructor(status: number) {
		super(status, 'CalDAV-Anmeldung fehlgeschlagen. Bitte Benutzername und Passwort der Verbindung prüfen.');
		this.name = 'CalDavAuthError';
	}
}

function authError(status = 401): never {
	throw new CalDavAuthError(status);
}

/** Server nicht erreichbar (DNS, Verbindung, Timeout). */
export class CalDavUnreachableError extends CalDavError {
	constructor(url: string) {
		let host = url;
		try {
			host = new URL(url).host;
		} catch {
			/* Rohwert anzeigen */
		}
		super(502, `CalDAV-Server ${host} ist nicht erreichbar.`);
		this.name = 'CalDavUnreachableError';
	}
}

// ── Discovery ─────────────────────────────────────────────────────────────

/**
 * Nutzer-URL normalisieren: nacktes "kalender.example.com" → https-URL.
 * (http bleibt nur erhalten, wenn es ausdrücklich angegeben wurde.)
 */
export function normalizeCalDavUrl(raw: string): string {
	const t = raw.trim().replace(/\s+/g, '');
	if (!t) return '';
	if (!/^https?:\/\//i.test(t)) return `https://${t}`;
	return t;
}

export interface HomeInfo {
	home: string;
	principal: string | null;
}

const PROPFIND_HOME = `<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <current-user-principal/>
    <calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav"/>
  </prop>
</propfind>`;

/**
 * Eine Kandidaten-URL per PROPFIND (Depth 0) auf Principal + Kalender-Home
 * abprüfen. Rückgabe:
 *  - { home, principal }            Kandidat ist ein CalDAV-Herkunftsort
 *  - { answered: true }             Server hat auf PROPFIND geantwortet, aber
 *                                   kein Principal/Home geliefert (→ URL selbst
 *                                   ist vermutlich schon das Home)
 *  - null                           kein CalDAV / nicht erreichbar (weiter)
 * Wirft nur bei Auth-Problemen (401/403).
 */
async function probeHome(
	settings: CalDavSettings,
	url: string
): Promise<(HomeInfo & { answered?: undefined }) | { answered: true } | null> {
	// Netzwerkfehler werfen hier durch: resolveHome überspringt dann alle
	// weiteren Pfade auf demselben Host, statt jeden einzeln auszuwarten.
	const r = await davRequest(settings, url, 'PROPFIND', PROPFIND_HOME, { Depth: '0' }, DISCOVERY_TIMEOUT_MS);
	if (r.status === 401 || r.status === 403) authError(r.status);
	if (r.status >= 400) return null;

	const doc = parseXml(r.text);
	const principalHrefs = collect(doc, 'current-user-principal').map((n: any) => collect(n, 'href').map(textOf).find((t: any) => t));
	const homeHrefs = collect(doc, 'calendar-home-set').map((n: any) => collect(n, 'href').map(textOf).find((t: any) => t));

	const principalHref = principalHrefs.find((h: any) => h);
	const homeHref = homeHrefs.find((h: any) => h);
	if (!principalHref && !homeHref) return { answered: true };

	let home = url;
	if (homeHref) home = new URL(homeHref, url).toString();
	else if (principalHref) home = new URL(principalHref, url).toString();
	const principal = principalHref ? new URL(principalHref, url).toString() : null;

	return { home, principal };
}

/**
 * Bekannte CalDAV-Pfade (RFC 6764 Well-Known + gängige Self-Hosting-Pfade),
 * mit denen eine Server-Root automatisch gefunden wird:
 * Radicale/Baïkal/Nextcloud/Xandikos … antworten auf /.well-known/caldav;
 * die übrigen sind Fallbacks für Server ohne Well-Known-Unterstützung.
 */
const KNOWN_CALDAV_PATHS = ['/.well-known/caldav', '/remote.php/dav/', '/dav/', '/caldav/'];

/**
 * Discover the CalDAV calendar-home. The URL entered by the user is tried
 * first; if it is only a server root, auto-discovery walks Well-Known and
 * well-known self-hosting paths — so entering just "https://kalender.example.com"
 * is enough for virtually every self-hosted CalDAV server.
 */
const DISCOVERY_TIMEOUT_MS = 8_000;
const HOME_CACHE_OK_MS = 10 * 60_000;
const HOME_CACHE_FAIL_MS = 60_000;
const homeCache = new Map<string, { until: number; home?: HomeInfo; error?: Error }>();

function homeCacheKey(settings: CalDavSettings): string {
	return `${settings.url}\n${settings.username}\n${settings.password}`;
}

/**
 * Discovery mit Cache: ein gefundenes Home gilt 10 Minuten, ein Fehlschlag
 * 1 Minute. So blockiert eine kaputte Zusatzverbindung nicht jeden Aufruf
 * erneut für die gesamte Discovery-Dauer.
 */
export async function resolveHome(settings: CalDavSettings): Promise<HomeInfo> {
	const key = homeCacheKey(settings);
	const cached = homeCache.get(key);
	if (cached && cached.until > Date.now()) {
		if (cached.error) throw cached.error;
		if (cached.home) return cached.home;
	}
	try {
		const home = await discoverHome(settings);
		homeCache.set(key, { until: Date.now() + HOME_CACHE_OK_MS, home });
		return home;
	} catch (e) {
		const error = e instanceof Error ? e : new Error(String(e));
		homeCache.set(key, { until: Date.now() + HOME_CACHE_FAIL_MS, error });
		throw error;
	}
}

/** Nur für Tests und nach dem Ändern einer Verbindung. */
export function clearHomeCache(): void {
	homeCache.clear();
}

async function discoverHome(settings: CalDavSettings): Promise<HomeInfo> {
	const base = settings.url.replace(/\/?$/, '/');

	// Kandidaten: erst die eingetragene URL, dann (falls sie nur die Server-
	// Wurzel ist) die bekannten CalDAV-Pfade abklappern.
	const candidates: string[] = [base];
	let originRoot: string | null = null;
	try {
		const u = new URL(base);
		originRoot = `${u.protocol}//${u.host}/`;
	} catch {
		/* ungültige URL → nur base als Kandidat */
	}
	if (originRoot) {
		for (const p of KNOWN_CALDAV_PATHS) {
			const cand = originRoot.slice(0, -1) + p;
			if (!candidates.includes(cand) && cand !== base) candidates.push(cand);
		}
		// Schemata-Fallback: blank-eingetragene Domains werden zu https
		// normalisiert; viele Heimnetz-Server laufen aber unter http
		// (und umgekehrt) → beide Schemata probieren.
		const alt = originRoot.startsWith('https:')
			? originRoot.replace('https:', 'http:')
			: originRoot.startsWith('http:')
				? originRoot.replace('http:', 'https:')
				: null;
		if (alt) {
			candidates.push(alt);
			for (const p of KNOWN_CALDAV_PATHS) candidates.push(alt.slice(0, -1) + p);
		}
	}

	let firstAuthError: CalDavError | null = null;
	const unreachableOrigins = new Set<string>();
	let anyAnswer = false;
	const originOf = (u: string) => {
		try {
			return new URL(u).origin;
		} catch {
			return u;
		}
	};
	for (const cand of candidates) {
		if (unreachableOrigins.has(originOf(cand))) continue;
		let info: Awaited<ReturnType<typeof probeHome>>;
		try {
			info = await probeHome(settings, cand);
			anyAnswer = true;
		} catch (e) {
			if (!(e instanceof CalDavError)) {
				// Netzwerk-/TLS-Fehler: dieser Host antwortet nicht, alle
				// weiteren Pfade dort überspringen.
				unreachableOrigins.add(originOf(cand));
				continue;
			}
			anyAnswer = true;
			// Auth-Fehler merken, aber andere Kandidaten weiter probieren —
			// ein 401 am falschen Pfad heißt nicht, dass die Zugangsdaten falsch sind.
			if (e instanceof CalDavError && (e.status === 401 || e.status === 403)) {
				firstAuthError ??= e;
				continue;
			}
			throw e;
		}
		if (!info) continue;
		if ('answered' in info) {
			// Server hat auf PROPFIND geantwortet, aber kein Principal/Home
			// geliefert → die Eingabe ist vermutlich schon das Kalender-Home.
			// Kein Grund, weitere Kandidaten zu probieren.
			return { home: cand.replace(/\/?$/, '/'), principal: null };
		}
		return info;
	}
	if (firstAuthError) throw firstAuthError;
	if (!anyAnswer) throw new CalDavUnreachableError(base);

	// Kein Discovery-Endpunkt gefunden – die URL selbst als Basis verwenden
	// (Server, deren URL direkt der Kalender ist, oder ältere Installationen).
	return { home: base, principal: null };
}

// ── Existenzprüfung + Kalender anlegen (interner Workflow-Speicher) ─────

/** Prüft per PROPFIND (Depth 0), ob eine Collection existiert. */
export async function collectionExists(settings: CalDavSettings, url: string): Promise<boolean> {
	const body = `<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <resourcetype/>
  </prop>
</propfind>`;
	const r = await davRequest(settings, url, 'PROPFIND', body, { Depth: '0' });
	if (r.status === 404) return false;
	if (r.status === 401 || r.status === 403) authError();
	return r.status < 400;
}

/**
 * Legt einen CalDAV-Kalender per MKCALENDAR an. Nur aufrufen, wenn absent.
 * `components` bestimmt, welche ICS-Komponenten erlaubt sind (Default:
 * VEVENT + VTODO). Für reine Aufgaben-Speicher (interner Workflow-Speicher)
 * explizit ['VTODO'] übergeben.
 */
export async function mkCalendar(
	settings: CalDavSettings,
	url: string,
	displayName: string,
	components: string[] = ['VEVENT', 'VTODO']
): Promise<void> {
	const compSet = components
		.map((c) => `<C:supported><C:comp-name>${c}</C:comp-name></C:supported>`)
		.join('');
	const body = `<?xml version="1.0" encoding="utf-8"?>
<C:mkcalendar xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:set>
    <D:prop>
      <D:displayname>${escapeXml(displayName)}</D:displayname>
      <C:supported-calendar-component-set>
        ${compSet}
      </C:supported-calendar-component-set>
    </D:prop>
  </D:set>
</C:mkcalendar>`;
	const r = await davRequest(settings, url, 'MKCALENDAR', body, { Depth: '0' });
	if (r.status === 200 || r.status === 201) return;
	// 401 = falsche Zugangsdaten; 403 dagegen bedeutet bei MKCALENDAR meist nur,
	// dass der Server das Anlegen von Kalendern grundsätzlich verbietet (z. B.
	// iCloud) — die Zugangsdaten sind dann trotzdem korrekt.
	if (r.status === 401) authError();
	throw new CalDavError(r.status, `CalDAV: Kalender "${displayName}" konnte nicht angelegt werden (HTTP ${r.status}).`);
}

// ── Collection verwalten (Löschen + Anzeigename) ─────────────────────────

/**
 * Löscht eine Collection (Kalender) per DELETE. 200/201/204 gelten als Erfolg,
 * sonst CalDavError mit Server-Status.
 */
export async function deleteCollection(settings: CalDavSettings, url: string): Promise<void> {
	const r = await davRequest(settings, url, 'DELETE', '');
	if (r.status === 200 || r.status === 201 || r.status === 204) return;
	throw new CalDavError(r.status, `CalDAV: Kalender konnte nicht gelöscht werden (HTTP ${r.status}).`);
}

/**
 * Setzt den Anzeigenamen einer Collection per PROPPATCH auf DAV:displayname.
 * true bei 200/207, false bei 400/403/405/501 (Server kann das nicht),
 * sonst CalDavError.
 */
export async function setCollectionDisplayName(
	settings: CalDavSettings,
	url: string,
	displayName: string
): Promise<boolean> {
	const body = `<?xml version="1.0" encoding="utf-8"?>
<D:propertyupdate xmlns:D="DAV:">
  <D:set>
    <D:prop>
      <D:displayname>${escapeXml(displayName)}</D:displayname>
    </D:prop>
  </D:set>
</D:propertyupdate>`;
	const r = await davRequest(settings, url, 'PROPPATCH', body);
	if (r.status === 200 || r.status === 207) return true;
	if (r.status === 400 || r.status === 403 || r.status === 405 || r.status === 501) return false;
	throw new CalDavError(r.status, `CalDAV: Anzeigename konnte nicht gesetzt werden (HTTP ${r.status}).`);
}

// ── Kalender-Liste ────────────────────────────────────────────────────────

export async function listCalendars(settings: CalDavSettings, home: string): Promise<CalDavCalendar[]> {
	const body = `<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <displayname/>
    <resourcetype/>
    <current-user-privilege-set/>
    <supported-calendar-component-set xmlns="urn:ietf:params:xml:ns:caldav"/>
  </prop>
</propfind>`;

	const url = home.replace(/\/?$/, '/');
	// Interner Workflow-Speicher: exakte URL ableiten und aus der Liste nehmen.
	// Diese Funktion versorgt UI-Kalenderliste, Event-Abfrage und Task-Abfrage –
	// ein einziger Filter hier hält den Speicher überall unsichtbar.
	const workflowsUrl = new URL(`${WORKFLOWS_CALENDAR}/`, url).toString();
	const r = await davRequest(settings, url, 'PROPFIND', body, { Depth: '1' });
	if (r.status === 401 || r.status === 403) authError();
	if (r.status >= 400) throw new Error(`CalDAV: Kalender-Liste nicht abrufbar (HTTP ${r.status}).`);

	const doc = parseXml(r.text);
	const responses = collect(doc, 'response');
	const out: CalDavCalendar[] = [];
	const seen = new Set<string>();

	for (const block of responses) {
		const calendars = collect(block, 'calendar');
		if (calendars.length === 0) continue; // kein Kalender-Ressource

		const hrefs = collect(block, 'href');
		const href = textOf(hrefs[0]);
		if (!href) continue;
		const full = new URL(href, url).toString();
		if (full === workflowsUrl) continue; // interner Workflow-Speicher, kein Benutzerkalender
		if (seen.has(full)) continue;
		seen.add(full);

		const name = textOf(collect(block, 'displayname')[0]) || 'Unbenannter Kalender';
		const hash = createHash('sha256').update(full).digest('hex').slice(0, 12);
		const color = PALETTE[parseInt(hash, 16) % PALETTE.length];

		// Schreibbarkeit: fehlt der Privilege-Knoten (Server nennt keine Rechte),
		// gilt der Kalender als beschreibbar; sonst zählt write-bind oder
		// write-content. collect() normalisiert Array- und Skalarformen.
		const privNode = collect(block, 'current-user-privilege-set').find(
			(n: any) => n != null && typeof n === 'object'
		);
		let writable = true;
		if (privNode !== undefined) {
			const privileges = collect(privNode, 'privilege');
			writable = privileges.some(
				(p: any) => p != null && typeof p === 'object' && ('write-bind' in p || 'write-content' in p)
			);
		}

		// Erlaubte ICS-Komponenten (C:supported-calendar-component-set → C:comp/C:name);
		// nennt der Server keine, gilt der Standard VEVENT + VTODO.
		const compNode = collect(block, 'supported-calendar-component-set').find(
			(n: any) => n != null && typeof n === 'object'
		);
		const comps = compNode
			? [...new Set(collect(compNode, 'comp')
					.flatMap((c: any) => collect(c, 'name').map(textOf))
					.filter((n: any): n is string => typeof n === 'string' && n !== ''))]
			: [];
		const supportedComponents = comps.length > 0 ? comps : ['VEVENT', 'VTODO'];

		out.push({ id: hash, name, color, url: full, writable, supportedComponents });
	}

	return out.sort((a, b) => a.name.localeCompare(b.name, 'de'));
}

// ── ics-Extraktion (Regex auf Roh-XML) ────────────────────────────────────

function stripCdata(s: string): string {
	let c = s.trim();
	if (c.startsWith('<![CDATA[')) {
		c = c.slice('<![CDATA['.length);
		if (c.endsWith(']]>')) c = c.slice(0, -3);
		c = c.trim();
	}
	return c;
}

function extractIcsFromBlock(block: string): string | null {
	// Fall A: direkter Text / CDATA
	const direct = stripCdata(block);
	if (direct.startsWith('BEGIN:VCALENDAR')) return direct;

	// Fall B: <...calendar-data> ... </...calendar-data>
	const m = block.match(
		/<(?:[a-zA-Z][\w]*:)?calendar-data[^>]*>([\s\S]*?)<\/(?:[a-zA-Z][\w]*:)?calendar-data\s*>/i
	);
	if (m) {
		const inner = stripCdata(m[1]);
		if (inner.startsWith('BEGIN:VCALENDAR')) return decodeXmlEntities(inner);
	}
	return null;
}

export function extractAllIcs(xml: string): string[] {
	const out: string[] = [];
	const openRe = /<(?:[a-zA-Z][\w]*:)?response\b[^>]*>/g;
	let m: RegExpExecArray | null;
	while ((m = openRe.exec(xml))) {
		const startIdx = m.index + m[0].length;
		const rest = xml.slice(startIdx);
		const cm = rest.match(/<\/(?:[a-zA-Z][\w]*:)?response\s*>/);
		if (!cm || cm.index == null) continue;
		const endIdx = startIdx + cm.index;
		const block = xml.slice(startIdx, endIdx);
		const ics = extractIcsFromBlock(block);
		if (ics) out.push(ics);
	}
	return out;
}

// ── Event-/Aufgaben-Abfrage (calendar-query-REPORT) ───────────────────────

/**
 * COMMON: Ein calendar-query-REPORT pro Kalender. `compName` bestimmt die
 * gefilterte Komponente (VEVENT oder VTODO); `timeRange` ist optional — fehlt
 * sie, wird ohne Zeitfenster angefragt (Aufgaben ohne DUE/DTSTART müssen
 * sonst je nach Server ausgefiltert werden).
 *
 * Fehlersemantik (für beide Aufrufer gleich): 401/403 → CalDavAuthError;
 * 400/405/501 → Fallback fetchAllObjects (REPORT nicht unterstützt);
 * Treffer ohne calendar-data → ebenfalls Fallback; sonstiger Fehlerstatus →
 * CalDavError.
 */
async function reportIcs(
	settings: CalDavSettings,
	calendarUrl: string,
	compName: 'VEVENT' | 'VTODO',
	timeRange?: { start: string; end: string }
): Promise<string[]> {
	const timeRangeXml = timeRange
		? `\n        <C:time-range start="${timeRange.start}" end="${timeRange.end}"/>\n      `
		: '';
	const report = `<?xml version="1.0" encoding="utf-8"?>
<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:prop>
    <D:getetag/>
    <C:calendar-data/>
  </D:prop>
  <C:filter>
    <C:comp-filter name="VCALENDAR">
      <C:comp-filter name="${compName}">${timeRangeXml}</C:comp-filter>
    </C:comp-filter>
  </C:filter>
</C:calendar-query>`;

	const url = calendarUrl.replace(/\/?$/, '/');
	const r = await davRequest(settings, url, 'REPORT', report, {
		Depth: '1',
		Accept: 'application/xml, text/calendar, */*'
	});

	// Zugangsfehler zuerst: sonst sähe ein falsches Passwort wie ein leerer
	// Kalender aus.
	if (r.status === 401 || r.status === 403) authError(r.status);

	const reportUnsupported = r.status === 400 || r.status === 405 || r.status === 501;
	if (!reportUnsupported && r.status >= 400) {
		const label = compName === 'VEVENT' ? 'Event-Abfrage' : 'Aufgaben-Abfrage';
		throw new CalDavError(r.status, `CalDAV: ${label} fehlgeschlagen (HTTP ${r.status}).`);
	}
	const icsList = reportUnsupported ? [] : extractAllIcs(r.text);
	// Treffer ohne calendar-data (Server ignoriert die Anfrage danach) oder
	// REPORT gar nicht unterstützt → Objekte einzeln laden. Ein leerer
	// Zeitraum (keine <response>) braucht keinen Fallback.
	const hasHits = /<(?:\w+:)?response[\s>]/i.test(r.text);
	if (reportUnsupported || (hasHits && icsList.length === 0)) {
		return fetchAllObjects(settings, url);
	}
	return icsList;
}

export async function fetchCalendarIcs(
	settings: CalDavSettings,
	calendar: CalDavCalendar,
	startIcs: string,
	endIcs: string
): Promise<string[]> {
	return reportIcs(settings, calendar.url, 'VEVENT', { start: startIcs, end: endIcs });
}

/**
 * Alle Aufgaben (VTODO) eines Kalenders in EINER Anfrage. Bewusst ohne
 * Zeitfenster: Aufgaben ohne DUE/DTSTART müssen mitkommen. Der comp-filter
 * VTODO spart das Laden aller Termin-Objekte, die nie Aufgaben sind.
 */
export async function fetchCalendarTodoIcs(settings: CalDavSettings, calendarUrl: string): Promise<string[]> {
	return reportIcs(settings, calendarUrl, 'VTODO');
}

/** Fallback: alle Objekte eines Kalenders per PROPFIND + parallelem GET. */
async function fetchAllObjects(settings: CalDavSettings, calendarUrl: string): Promise<string[]> {
	const urls = await listCalendarsEvents(settings, calendarUrl);
	const out: string[] = [];
	let next = 0;
	const worker = async () => {
		while (next < urls.length) {
			const url = urls[next++];
			const gr = await davRequest(settings, url, 'GET', '');
			if (gr.status === 200 && gr.text.includes('BEGIN:VCALENDAR')) out.push(gr.text);
		}
	};
	await Promise.all(Array.from({ length: Math.min(8, urls.length) }, worker));
	return out;
}

async function listCalendarsEvents(settings: CalDavSettings, calendarUrl: string): Promise<string[]> {
	const base = calendarUrl.replace(/\/?$/, '/');
	const body = `<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <getetag/>
  </prop>
</propfind>`;
	const r = await davRequest(settings, base, 'PROPFIND', body, { Depth: '1' });
	if (r.status === 401 || r.status === 403) authError(r.status);
	if (r.status >= 400) throw new CalDavError(r.status, `CalDAV: Objekt-Liste nicht abrufbar (HTTP ${r.status}).`);
	const doc = parseXml(r.text);
	const responses = collect(doc, 'response');
	const urls: string[] = [];
	for (const block of responses) {
		const href = textOf(collect(block, 'href')[0]);
		if (!href) continue;
		if (!href.toLowerCase().endsWith('.ics')) continue;
		if (href.toLowerCase().includes('collection')) continue;
		urls.push(new URL(href, base).toString());
	}
	return urls;
}

// ── Objekt-Liste (PROPFIND mit etag) ──────────────────────────────────────

export interface CalendarObject {
	url: string;
	etag: string;
}

export async function listCalendarObjects(
	settings: CalDavSettings,
	calendarUrl: string
): Promise<CalendarObject[]> {
	const base = calendarUrl.replace(/\/?$/, '/');
	const body = `<?xml version="1.0" encoding="utf-8"?>
<propfind xmlns="DAV:">
  <prop>
    <getetag/>
  </prop>
</propfind>`;
	const r = await davRequest(settings, base, 'PROPFIND', body, { Depth: '1' });
	if (r.status === 401 || r.status === 403) authError();
	if (r.status >= 400) throw new CalDavError(r.status, `CalDAV: Objekt-Liste nicht abrufbar (HTTP ${r.status}).`);

	const doc = parseXml(r.text);
	const responses = collect(doc, 'response');
	const out: CalendarObject[] = [];

	for (const block of responses) {
		const href = textOf(collect(block, 'href')[0]);
		if (!href) continue;
		if (!href.toLowerCase().endsWith('.ics')) continue;
		if (href.toLowerCase().includes('collection')) continue;
		const full = new URL(href, base).toString();
		const etag = textOf(collect(block, 'getetag')[0]) ?? '';
		out.push({ url: full, etag });
	}

	return out;
}

// ── GET einzelnes Objekt ──────────────────────────────────────────────────

/** Wie getObjectIcs, liefert zusätzlich den ETag aus der GET-Antwort (falls vorhanden). */
export async function getObjectWithEtag(
	settings: CalDavSettings,
	url: string
): Promise<{ ics: string; etag?: string } | null> {
	// Ohne Kompression anfragen: Apache-mod_deflate hängt sonst "-gzip" an den
	// ETag, der dann bei If-Match (PUT/DELETE) nie mehr passt (412).
	const r = await davRequest(settings, url, 'GET', '', { 'Accept-Encoding': 'identity' });
	if (r.status === 200 && r.text.includes('BEGIN:VCALENDAR')) {
		return { ics: r.text, etag: r.headers['etag'] || undefined };
	}
	return null;
}

export async function getObjectIcs(settings: CalDavSettings, url: string): Promise<string | null> {
	const r = await davRequest(settings, url, 'GET', '');
	if (r.status === 200 && r.text.includes('BEGIN:VCALENDAR')) return r.text;
	return null;
}

// ── UID-Suche (list + parallel GET mit Early-Exit) ───────────────────────

const SEARCH_CONCURRENCY = 8;

function uidMatchesIcs(ics: string, uid: string): boolean {
	try {
		const j = Ical.parse(ics.replace(/\r\n[ \t]/g, '').replace(/\n[ \t]/g, '')) as any;
		const comp = new Ical.Component(j);
		const vevents: any[] = comp.getAllSubcomponents('vevent') ?? [];
		const vtodos: any[] = comp.getAllSubcomponents('vtodo') ?? [];
		for (const v of [...vevents, ...vtodos]) {
			if (v.getFirstPropertyValue?.('uid') === uid) return true;
		}
	} catch {
		/* parse failed */
	}
	return false;
}

export async function findObjectByUid(
	settings: CalDavSettings,
	calendar: CalDavCalendar,
	uid: string
): Promise<{ url: string; etag: string; ics: string } | null> {
	// Direkter Treffer: Von Horizont angelegte Objekte heißen <uid>.ics (siehe
	// createEvent/createTask). Bei URL-sicheren Zeichen (kein Pfad-Traversal,
	// '?', '#') zuerst per GET auf <uid>.ics prüfen — das spart PROPFIND +
	// bis zu N GETs. Ein fremd angelegtes Objekt (Dateiname != UID) liefert
	// 404 → der Scan unten findet es trotzdem.
	if (/^[A-Za-z0-9._@-]{1,200}$/.test(uid)) {
		const url = `${calendar.url.replace(/\/?$/, '/')}${encodeURIComponent(uid)}.ics`;
		const direct = await getObjectWithEtag(settings, url);
		// Nur akzeptieren, wenn die UID im Objekt wirklich passt UND ein starker
		// ETag vorliegt (ohne ETag wäre putIcs ohne If-Match ungeschützt; ein
		// schwacher W/-ETag passt bei If-Match nie → 412). Sonst lieber der
		// Scan, der den ETag per PROPFIND holt.
		if (direct != null && direct.etag && !direct.etag.startsWith('W/') && uidMatchesIcs(direct.ics, uid)) {
			return { url, etag: direct.etag, ics: direct.ics };
		}
	}

	const objects = await listCalendarObjects(settings, calendar.url);
	if (objects.length === 0) return null;

	let found: { url: string; etag: string; ics: string } | null = null;
	let stop = false;

	for (let i = 0; i < objects.length && !stop; i += SEARCH_CONCURRENCY) {
		const batch = objects.slice(i, i + SEARCH_CONCURRENCY);
		const results = await Promise.all(
			batch.map(async (obj) => {
				if (stop) return null;
				const ics = await getObjectIcs(settings, obj.url);
				if (ics == null) return null;
				if (uidMatchesIcs(ics, uid)) {
					if (!stop) {
						stop = true;
						return { url: obj.url, etag: obj.etag, ics };
					}
				}
				return null;
			})
		);
		for (const r of results) {
			if (r != null) {
				found = r;
				stop = true;
				break;
			}
		}
	}

	return found;
}

// ── PUT (schreiben/aktualisieren) ────────────────────────────────────────

export async function putIcs(
	settings: CalDavSettings,
	url: string,
	ics: string,
	etag?: string
): Promise<string | null> {
	const extraHeaders: Record<string, string> = {
		'Content-Type': 'text/calendar; charset=utf-8'
	};
	if (etag) extraHeaders['If-Match'] = etag;
	const r = await davRequest(settings, url, 'PUT', ics, extraHeaders);
	if (r.status === 412) {
		throw new CalDavError(
			409,
			'ETag-Mismatch: Der Eintrag wurde seit der Abfrage verändert. Bitte aktualisieren und erneut versuchen.'
		);
	}
	if (r.status === 401 || r.status === 403) authError();
	if (r.status >= 400) throw new CalDavError(r.status, `CalDAV: PUT fehlgeschlagen (HTTP ${r.status}).`);
	return r.headers['etag'] ?? null;
}

// ── DELETE ────────────────────────────────────────────────────────────────

export async function deleteIcs(settings: CalDavSettings, url: string, etag?: string): Promise<void> {
	const extraHeaders: Record<string, string> = {};
	if (etag) extraHeaders['If-Match'] = etag;
	const r = await davRequest(settings, url, 'DELETE', '', extraHeaders);
	if (r.status === 412) {
		throw new CalDavError(409, 'ETag-Mismatch: Der Eintrag wurde seit der Abfrage verändert.');
	}
	if (r.status === 401 || r.status === 403) authError();
	if (r.status >= 400 && r.status !== 404) {
		throw new CalDavError(r.status, `CalDAV: DELETE fehlgeschlagen (HTTP ${r.status}).`);
	}
}
