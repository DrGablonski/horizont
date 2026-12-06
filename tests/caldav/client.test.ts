// Tests für Event-Abfrage und Discovery im CalDAV-Client. guardedFetch wird
// durch eine Attrappe ersetzt, die Antworten pro Methode/URL liefert.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavSettings } from '$lib/types';

type Handler = (url: string, init: RequestInit) => Response | Promise<Response>;
let handler: Handler = () => new Response('', { status: 404 });
const calls: string[] = [];

const realGuard = await import('$server/lib/urlGuard');
mock.module('$server/lib/urlGuard', () => ({
	...realGuard,
	guardedFetch: async (url: string, _label: string, init: RequestInit) => {
		calls.push(`${init.method} ${url}`);
		return handler(url, init);
	}
}));

const {
	CalDavAuthError,
	CalDavError,
	CalDavUnreachableError,
	clearHomeCache,
	fetchCalendarIcs,
	fetchCalendarTodoIcs,
	findObjectByUid,
	resolveHome
} = await import('$server/caldav/client');

const settings = { url: 'https://dav.test/cal/', username: 'u', password: 'p' } as CalDavSettings;
const calendar = { id: 'c', name: 'Privat', color: '#000', url: 'https://dav.test/cal/privat/' } as CalDavCalendar;

const ICS =
	'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:a\r\nDTSTART:20251201T090000Z\r\nEND:VEVENT\r\nEND:VCALENDAR';

function multistatus(inner: string): Response {
	return new Response(
		`<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">${inner}</d:multistatus>`,
		{
			status: 207
		}
	);
}

beforeEach(() => {
	calls.length = 0;
	clearHomeCache();
});

describe('fetchCalendarIcs', () => {
	it('fragt calendar-data an und lädt keine Objekte einzeln', async () => {
		let body = '';
		handler = (_url, init) => {
			body = String(init.body);
			return multistatus(
				`<d:response><d:href>/cal/privat/a.ics</d:href><d:propstat><d:prop><d:getetag>"1"</d:getetag><c:calendar-data>${ICS}</c:calendar-data></d:prop></d:propstat></d:response>`
			);
		};
		const res = await fetchCalendarIcs(settings, calendar, '20251201T000000Z', '20251208T000000Z');
		expect(body).toContain('calendar-data');
		expect(res).toHaveLength(1);
		expect(calls).toHaveLength(1);
	});

	it('macht bei leerem Zeitraum keinen Fallback', async () => {
		handler = () => multistatus('');
		const res = await fetchCalendarIcs(settings, calendar, '20251201T000000Z', '20251208T000000Z');
		expect(res).toEqual([]);
		expect(calls).toHaveLength(1);
	});

	it('meldet abgelehnte Zugangsdaten statt eines leeren Kalenders', async () => {
		handler = () => new Response('', { status: 401 });
		await expect(fetchCalendarIcs(settings, calendar, '20251201T000000Z', '20251208T000000Z')).rejects.toBeInstanceOf(
			CalDavAuthError
		);
	});
});

describe('fetchCalendarTodoIcs', () => {
	const ICS_TODO =
		'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VTODO\r\nUID:t1\r\nSUMMARY:Aufgabe\r\nEND:VTODO\r\nEND:VCALENDAR';

	it('fragt alle VTODOs in einem REPORT an — ohne Zeitfenster', async () => {
		let body = '';
		handler = (_url, init) => {
			body = String(init.body);
			return multistatus(
				`<d:response><d:href>/cal/privat/t1.ics</d:href><d:propstat><d:prop><d:getetag>"1"</d:getetag><c:calendar-data>${ICS_TODO}</c:calendar-data></d:prop></d:propstat></d:response>`
			);
		};
		const res = await fetchCalendarTodoIcs(settings, 'https://dav.test/cal/privat/');
		expect(res).toHaveLength(1);
		expect(calls).toHaveLength(1);
		expect(calls[0]).toContain('REPORT');
		// VTODO-Filter; bewusst OHNE time-range: Aufgaben ohne DUE/DTSTART
		// müssten sonst je nach Server ausgefiltert werden.
		expect(body).toContain('name="VTODO"');
		expect(body).not.toContain('time-range');
	});

	it('lädt bei nicht unterstütztlem REPORT die Objekte einzeln (Fallback)', async () => {
		handler = (_url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					`<d:response><d:href>/cal/privat/t1.ics</d:href><d:propstat><d:prop><d:getetag>"1"</d:getetag></d:prop></d:propstat></d:response>`
				);
			}
			if (init.method === 'GET') return new Response(ICS_TODO, { status: 200 });
			return new Response('', { status: 400 }); // REPORT nicht unterstützt
		};
		const res = await fetchCalendarTodoIcs(settings, 'https://dav.test/cal/privat/');
		expect(res).toEqual([ICS_TODO]);
		// REPORT (400) + PROPFIND + GET
		expect(calls).toHaveLength(3);
	});

	it('meldet einen nicht vorhandenen Kalender als CalDavError 404', async () => {
		handler = () => new Response('', { status: 404 });
		const err = await fetchCalendarTodoIcs(settings, 'https://dav.test/cal/privat/').catch(e => e);
		expect(err).toBeInstanceOf(CalDavError);
		expect((err as { status: number }).status).toBe(404);
	});
});

describe('findObjectByUid', () => {
	const icsFor = (uid: string): string =>
		`BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:${uid}\r\nDTSTART:20251201T090000Z\r\nEND:VEVENT\r\nEND:VCALENDAR`;

	it('findet ein Horizont-Objekt mit genau einem GET (kein PROPFIND, kein Scan)', async () => {
		const uid = 'horizont-abc123';
		handler = (url, init) => {
			if (init.method === 'GET' && url.endsWith(`${uid}.ics`)) {
				return new Response(icsFor(uid), { status: 200, headers: { ETag: '"7"' } });
			}
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.etag).toBe('"7"');
		expect(found?.ics).toContain(uid);
		expect(calls).toHaveLength(1);
		expect(calls[0]).toBe(`GET ${calendar.url}${uid}.ics`);
	});

	it('fällt bei 404 auf den Scan zurück (fremd benanntes Objekt)', async () => {
		const uid = 'horizont-fremd';
		const file = 'fremd999';
		handler = (url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					`<d:response><d:href>/cal/privat/${file}.ics</d:href><d:propstat><d:prop><d:getetag>"9"</d:getetag></d:prop></d:propstat></d:response>`
				);
			}
			if (init.method === 'GET' && url.endsWith(`${file}.ics`)) {
				return new Response(icsFor(uid), { status: 200, headers: { ETag: '"9"' } });
			}
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.url).toBe(`https://dav.test/cal/privat/${file}.ics`);
		expect(found?.etag).toBe('"9"');
		// direkter GET (404) + PROPFIND + GET = 3 Requests
		expect(calls).toHaveLength(3);
	});

	it('akzeptiert ein Objekt mit fremder UID nicht und scannt weiter', async () => {
		const uid = 'horizont-echt';
		handler = (url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					[
						`<d:response><d:href>/cal/privat/a.ics</d:href><d:propstat><d:prop><d:getetag>"1"</d:getetag></d:prop></d:propstat></d:response>`,
						`<d:response><d:href>/cal/privat/b.ics</d:href><d:propstat><d:prop><d:getetag>"2"</d:getetag></d:prop></d:propstat></d:response>`
					].join('')
				);
			}
			if (init.method === 'GET') {
				// a.ics und der direkte Weg (horizont-echt.ics) tragen eine fremde UID.
				const file = url.slice(url.lastIndexOf('/') + 1, -4);
				const foreign = file !== 'b';
				return new Response(icsFor(foreign ? 'fremd-uid' : uid), {
					status: 200,
					headers: { ETag: foreign ? '"1"' : '"2"' }
				});
			}
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.url).toBe('https://dav.test/cal/privat/b.ics');
		expect(found?.etag).toBe('"2"');
		// direkter GET (fremde UID) + PROPFIND + 2 GETs = 4 Requests
		expect(calls).toHaveLength(4);
	});

	it('fällt zurück, wenn der direkte GET keinen ETag liefert', async () => {
		const uid = 'horizont-ohne-etag';
		handler = (_url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					`<d:response><d:href>/cal/privat/${uid}.ics</d:href><d:propstat><d:prop><d:getetag>"5"</d:getetag></d:prop></d:propstat></d:response>`
				);
			}
			if (init.method === 'GET') return new Response(icsFor(uid), { status: 200 }); // kein ETag
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.etag).toBe('"5"');
		// direkter GET (ohne ETag) + PROPFIND + GET = 3 Requests
		expect(calls).toHaveLength(3);
	});

	it('fällt bei schwachem ETag zurück (If-Match passte nie) und fragt unkomprimiert an', async () => {
		const uid = 'horizont-schwach';
		let acceptEncoding = null as string | null;
		handler = (_url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					`<d:response><d:href>/cal/privat/${uid}.ics</d:href><d:propstat><d:prop><d:getetag>"6"</d:getetag></d:prop></d:propstat></d:response>`
				);
			}
			if (init.method === 'GET') {
				acceptEncoding ??= new Headers(init.headers).get('accept-encoding');
				return new Response(icsFor(uid), { status: 200, headers: { ETag: 'W/"6"' } });
			}
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.etag).toBe('"6"');
		expect(acceptEncoding).toBe('identity');
		// direkter GET (schwacher ETag) + PROPFIND + GET
		expect(calls).toHaveLength(3);
	});

	it('meldet Auth-Fehler weiter, wenn auch der Scan abgelehnt wird', async () => {
		handler = () => new Response('', { status: 401 });
		const err = await findObjectByUid(settings, calendar, 'horizont-x').catch(e => e);
		expect(err).toBeInstanceOf(CalDavAuthError);
	});

	it('überspringt den direkten GET bei unsicheren UID-Zeichen', async () => {
		const uid = 'uid mit leerzeichen';
		handler = (_url, init) => {
			if (init.method === 'PROPFIND') {
				return multistatus(
					`<d:response><d:href>/cal/privat/x.ics</d:href><d:propstat><d:prop><d:getetag>"3"</d:getetag></d:prop></d:propstat></d:response>`
				);
			}
			if (init.method === 'GET') {
				return new Response(icsFor(uid), { status: 200, headers: { ETag: '"3"' } });
			}
			return new Response('', { status: 404 });
		};
		const found = await findObjectByUid(settings, calendar, uid);
		expect(found?.etag).toBe('"3"');
		// kein direkter GET: PROPFIND + GET
		expect(calls).toHaveLength(2);
		expect(calls[0]).toContain('PROPFIND');
	});
});

describe('resolveHome', () => {
	it('gibt bei nicht erreichbarem Server schnell auf (ein Versuch pro Host)', async () => {
		handler = () => {
			throw new TypeError('fetch failed');
		};
		await expect(resolveHome(settings)).rejects.toBeInstanceOf(CalDavUnreachableError);
		// https- und http-Variante je einmal, nicht alle bekannten Pfade.
		expect(calls).toHaveLength(2);
	});

	it('merkt sich einen Fehlschlag kurz und fragt nicht sofort erneut', async () => {
		handler = () => {
			throw new TypeError('fetch failed');
		};
		await expect(resolveHome(settings)).rejects.toBeInstanceOf(CalDavUnreachableError);
		const before = calls.length;
		await expect(resolveHome(settings)).rejects.toBeInstanceOf(CalDavUnreachableError);
		expect(calls.length).toBe(before);
	});
});
