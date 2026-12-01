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

const { CalDavAuthError, CalDavUnreachableError, clearHomeCache, fetchCalendarIcs, resolveHome } = await import(
	'$server/caldav/client'
);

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
