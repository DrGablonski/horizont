// Regressionstests für das Aufgaben-Listing (C1): pro Kalender genügt ein
// einziger VTODO-REPORT; Kalender ohne VTODO-Unterstützung werden
// übersprungen; Fehler pro Kalender werden gesammelt.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavConnection, CalendarView } from '$lib/types';
import type { ResolvedCalendar } from '$server/caldav/multi';

/** Ein REPORT-Antwort-Inhalt mit zwei VTODOs und einem VEVENT (der wird ignoriert). */
const ICS_MIX = [
	'BEGIN:VCALENDAR',
	'VERSION:2.0',
	'BEGIN:VTODO',
	'UID:t1',
	'SUMMARY:Erste Aufgabe',
	'END:VTODO',
	'BEGIN:VTODO',
	'UID:t2',
	'SUMMARY:Zweite Aufgabe',
	'END:VTODO',
	'BEGIN:VEVENT',
	'UID:e1',
	'DTSTART:20251201T090000Z',
	'END:VEVENT',
	'END:VCALENDAR'
].join('\r\n');

const todoUrls: string[] = [];
const listUrls: string[] = [];
const getObjectUrls: string[] = [];
/** Von createTask geschriebene ICS-Ressourcen. */
const written: string[] = [];
/** URL, deren REPORT simuliert fehlschlägt. */
let failFor: string | null = null;

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async () => ({ home: 'https://dav.test/' }),
	listCalendars: async () => [
		{ id: 'privat', name: 'Privat', color: '#000000', url: 'https://dav.test/privat/', writable: true }
	],
	putIcs: async (_s: unknown, _url: string, ics: string) => {
		written.push(ics);
	},
	fetchCalendarTodoIcs: async (_s: unknown, url: string) => {
		todoUrls.push(url);
		if (failFor === url) throw new Error('REPORT kaputt');
		return [ICS_MIX];
	},
	listCalendarObjects: async (_s: unknown, url: string) => {
		listUrls.push(url);
		return [{ url: `${url}obj.ics`, etag: '"1"' }];
	},
	getObjectIcs: async (_s: unknown, url: string) => {
		getObjectUrls.push(url);
		return ICS_MIX;
	}
}));

const { createTask, listAllTasksForItems } = await import('$server/lib/write');
const { todayKey } = await import('$lib/dates');

const connection: CalDavConnection = {
	id: 'conn1',
	name: 'V',
	url: 'https://dav.test/',
	username: 'u',
	password: 'p',
	role: 'primary',
	provider: 'generic'
};

function view(id: string, name: string, supportedComponents: string[]): ResolvedCalendar {
	const calendar: CalendarView = {
		id,
		name,
		color: '#000',
		url: `https://dav.test/${id}/`,
		writable: true,
		writeDisabled: false,
		hidden: false,
		isDefault: false,
		order: null,
		colorOverride: null,
		supportedComponents,
		connectionName: connection.name,
		connectionId: connection.id,
		role: connection.role
	};
	return { connection, calendar };
}

beforeEach(() => {
	todoUrls.length = 0;
	listUrls.length = 0;
	getObjectUrls.length = 0;
	failFor = null;
});

describe('listAllTasksForItems (VTODO-REPORT)', () => {
	it('lädt alle Tasks eines Kalenders per REPORT — kein PROPFIND, kein GET je Objekt', async () => {
		const items = [view('cal1', 'Kalender 1', ['VEVENT', 'VTODO'])];
		const tasks = await listAllTasksForItems(items);
		expect(todoUrls).toEqual(['https://dav.test/cal1/']);
		expect(listUrls).toEqual([]);
		expect(getObjectUrls).toEqual([]);
		// VEVENTs im REPORT werden ignoriert, beide VTODOs gelesen.
		expect(tasks.map(t => t.uid).sort()).toEqual(['t1', 't2']);
	});

	it('überspringt Kalender ohne VTODO-Unterstützung', async () => {
		const items = [view('cal1', 'Nur Termine', ['VEVENT'])];
		const tasks = await listAllTasksForItems(items);
		expect(todoUrls).toEqual([]);
		expect(tasks).toEqual([]);
	});

	it('fragt Kalender ohne Server-Angabe trotzdem ab (Default ist VEVENT+VTODO)', async () => {
		const items = [view('cal1', 'Unbekannt', [])];
		const tasks = await listAllTasksForItems(items);
		expect(todoUrls).toEqual(['https://dav.test/cal1/']);
		expect(tasks).toHaveLength(2);
	});

	it('sammelt Fehler pro Kalender, ohne die anderen zu blockieren', async () => {
		failFor = 'https://dav.test/cal2/';
		const items = [view('cal1', 'Kalender 1', ['VEVENT', 'VTODO']), view('cal2', 'Kalender 2', ['VEVENT', 'VTODO'])];
		const errors: string[] = [];
		const tasks = await listAllTasksForItems(items, errors);
		expect(tasks.map(t => t.uid).sort()).toEqual(['t1', 't2']);
		expect(errors).toEqual(['Aufgaben (Kalender 2): REPORT kaputt']);
	});
});

describe('createTask – Fälligkeit', () => {
	// Eigene Verbindung: Der Kalender-Cache ist nach Verbindung geschlüsselt.
	const connections = [{ ...connection, id: 'conn-task-due' }];

	beforeEach(() => {
		written.length = 0;
	});

	it('fehlende Angabe bedeutet heute', async () => {
		const task = await createTask('task-due-user', connections, { summary: 'A', calendarId: 'privat' });
		expect(task.dueKey).toBe(todayKey());
		expect(written[0]).toContain(`DUE;VALUE=DATE:${todayKey().replaceAll('-', '')}`);
	});

	it('kind „none" legt wirklich ohne Fälligkeit an', async () => {
		const task = await createTask('task-due-user', connections, {
			summary: 'B',
			calendarId: 'privat',
			due: { kind: 'none' }
		});
		expect(task.dueKey).toBeUndefined();
		expect(task.dueMs).toBeUndefined();
		expect(written[0]).not.toContain('DUE');
	});
});
