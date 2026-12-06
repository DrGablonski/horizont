// Mehrkalender-Betrieb: Rollen der Verbindungen, Kalender-Präferenzen und die
// Wahl des Schreibziels. Der CalDAV-Client ist durch feste Kalenderlisten pro
// Verbindung ersetzt; eine URL mit „kaputt“ simuliert einen ausgefallenen Server.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavConnection } from '$lib/types';

const calendarsByServer: Record<string, CalDavCalendar[]> = {};
const puts: string[] = [];
/** Zählung für den Kalenderlisten-Cache (N1). */
const listCalCalls: string[] = [];

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async (conn: CalDavConnection) => {
		if (conn.url.includes('kaputt')) throw new Error('Server nicht erreichbar');
		return { home: `${conn.url}/` };
	},
	listCalendars: async (conn: CalDavConnection) => {
		listCalCalls.push(conn.url);
		return calendarsByServer[conn.url] ?? [];
	},
	putIcs: async (_s: unknown, url: string) => {
		puts.push(url);
		return '"1"';
	}
}));

const { createConnection, listConnections, setPrimaryConnection, getPrimaryConnection, removeConnection } =
	await import('$server/store/connections');
const { updateCalendarPref, setDefaultCalendar, getCalendarPrefs, getDefaultCalendarId } = await import(
	'$server/store/calendarPrefs'
);
const { resolveCalendarViews, resolveWriteTarget } = await import('$server/caldav/multi');
const { createEvent, ReadOnlyError } = await import('$server/lib/write');

let n = 0;
let user = '';

function cal(id: string, server: string, extra: Partial<CalDavCalendar> = {}): CalDavCalendar {
	return { id, name: id, color: '#123456', url: `${server}/${id}/`, ...extra };
}

/** Hauptverbindung mit zwei Kalendern, Zusatzverbindung mit einem. */
function setup() {
	const main = createConnection(user, { name: 'Haupt', url: `https://haupt-${n}.test`, username: 'u', password: 'p' });
	const extra = createConnection(user, {
		name: 'Zusatz',
		url: `https://zusatz-${n}.test`,
		username: 'u',
		password: 'p'
	});
	calendarsByServer[main.url] = [cal('m-privat', main.url), cal('m-arbeit', main.url)];
	// Alphabetisch vor den Hauptkalendern: das Schreibziel darf trotzdem nicht hier landen.
	calendarsByServer[extra.url] = [cal('a-familie', extra.url)];
	return { main, extra, conns: listConnections(user) };
}

beforeEach(() => {
	n += 1;
	user = `test-user-${n}`;
	puts.length = 0;
	listCalCalls.length = 0;
});

describe('Verbindungen & Rollen', () => {
	it('erste Verbindung wird primary, jede weitere secondary', () => {
		const { conns } = setup();
		expect(conns.map(c => c.role)).toEqual(['primary', 'secondary']);
	});

	it('setPrimaryConnection tauscht die Rolle, es gibt immer genau eine primary', () => {
		const { extra } = setup();
		setPrimaryConnection(user, extra.id);
		expect(
			listConnections(user)
				.filter(c => c.role === 'primary')
				.map(c => c.id)
		).toEqual([extra.id]);
		expect(() => setPrimaryConnection(user, 'gibt-es-nicht')).toThrow('Verbindung nicht gefunden.');
	});

	it('Löschen der primary lässt die nächste nachrücken', () => {
		const { main, extra } = setup();
		removeConnection(user, main.id);
		expect(getPrimaryConnection(user)?.id).toBe(extra.id);
	});

	it('liest das alte Dateiformat (Version 1 ohne primaryId)', async () => {
		const { mkdirSync, writeFileSync } = await import('node:fs');
		const { join } = await import('node:path');
		const dir = join(process.env.DATA_DIR as string, 'users', user);
		mkdirSync(dir, { recursive: true });
		const v1 = {
			version: 1,
			connections: [
				{ id: 'a', name: 'A', url: 'https://a.test', username: '', password: '' },
				{ id: 'b', name: 'B', url: 'https://b.test', username: '', password: '' }
			]
		};
		writeFileSync(join(dir, 'connections.json'), JSON.stringify(v1));
		expect(listConnections(user).map(c => [c.id, c.role, c.provider])).toEqual([
			['a', 'primary', 'generic'],
			['b', 'secondary', 'generic']
		]);
	});
});

describe('Kalender-Präferenzen', () => {
	it('nur ein Standardkalender; null-Patch löscht den Eintrag; ungültige Farben fallen weg', () => {
		setDefaultCalendar(user, 'x');
		setDefaultCalendar(user, 'y');
		expect(getDefaultCalendarId(user)).toBe('y');
		expect(getCalendarPrefs(user).x).toBeUndefined();
		updateCalendarPref(user, 'y', { color: 'rot' as string, hidden: true });
		expect(getCalendarPrefs(user).y).toEqual({ isDefault: true, hidden: true });
		updateCalendarPref(user, 'y', null);
		expect(getCalendarPrefs(user)).toEqual({});
	});
});

describe('Kalenderansicht', () => {
	it('sammelt Kalender aller Verbindungen und blendet ausgeblendete aus', async () => {
		const { conns } = setup();
		updateCalendarPref(user, 'm-arbeit', { hidden: true });
		const visible = await resolveCalendarViews(user, conns);
		expect(visible.calendars.map(c => c.id).sort()).toEqual(['a-familie', 'm-privat']);
		const all = await resolveCalendarViews(user, conns, { includeHidden: true });
		expect(all.calendars).toHaveLength(3);
		expect(all.calendars.find(c => c.id === 'a-familie')?.role).toBe('secondary');
	});

	it('eine ausgefallene Verbindung blockiert die anderen nicht', async () => {
		setup();
		createConnection(user, { name: 'Weg', url: `https://kaputt-${n}.test`, username: '', password: '' });
		const res = await resolveCalendarViews(user, listConnections(user));
		expect(res.calendars).toHaveLength(3);
		expect(res.errors).toEqual(['Weg: Server nicht erreichbar']);
	});

	it('sortiert nach order, dann Name', async () => {
		const { conns } = setup();
		updateCalendarPref(user, 'm-privat', { order: 1 });
		const res = await resolveCalendarViews(user, conns);
		expect(res.calendars.map(c => c.id)).toEqual(['m-privat', 'a-familie', 'm-arbeit']);
	});

	it('cacht die Kalenderliste je Verbindung (N1): zweiter Aufruf ohne neuen PROPFIND', async () => {
		const { conns } = setup();
		await resolveCalendarViews(user, conns);
		const before = listCalCalls.length;
		await resolveCalendarViews(user, conns);
		// Beide Verbindungen wurden beim ersten Aufruf abgefragt, beim
		// zweiten nicht noch einmal.
		expect(before).toBe(2);
		expect(listCalCalls.length).toBe(2);
	});
});

describe('Schreibziel', () => {
	it('ohne Angabe: erster beschreibbarer Kalender der Hauptverbindung', async () => {
		const { conns } = setup();
		expect((await resolveWriteTarget(user, conns)).calendar.id).toBe('m-arbeit');
	});

	it('ohne Angabe: der Standardkalender gewinnt, auch auf der Zusatzverbindung', async () => {
		const { conns } = setup();
		setDefaultCalendar(user, 'a-familie');
		expect((await resolveWriteTarget(user, conns)).calendar.id).toBe('a-familie');
	});

	it('überspringt ausgeblendete und schreibgeschützte Kalender', async () => {
		const { conns } = setup();
		updateCalendarPref(user, 'm-arbeit', { hidden: true });
		updateCalendarPref(user, 'm-privat', { writeDisabled: true });
		expect((await resolveWriteTarget(user, conns)).calendar.id).toBe('a-familie');
	});

	it('Server-Rechte zählen: writable=false ist nie Ziel', async () => {
		const { main, conns } = setup();
		calendarsByServer[main.url] = [cal('m-nurlesen', main.url, { writable: false })];
		updateCalendarPref(user, 'a-familie', { writeDisabled: true });
		await expect(resolveWriteTarget(user, conns)).rejects.toThrow('Kein beschreibbarer Kalender gefunden.');
	});

	it('explizites Ziel: unbekannt bzw. schreibgeschützt wird abgelehnt', async () => {
		const { conns } = setup();
		await expect(resolveWriteTarget(user, conns, 'nope')).rejects.toThrow('Kalender nicht gefunden.');
		updateCalendarPref(user, 'a-familie', { writeDisabled: true });
		await expect(resolveWriteTarget(user, conns, 'a-familie')).rejects.toThrow('schreibgeschützt');
	});
});

describe('Schreibpfade', () => {
	const input = { summary: 'Test', allDay: true, dayKey: '2026-12-24' };

	it('createEvent ohne calendarId schreibt in den Standardkalender', async () => {
		const { conns } = setup();
		setDefaultCalendar(user, 'm-privat');
		await createEvent(user, conns, input);
		expect(puts).toHaveLength(1);
		expect(puts[0]).toStartWith(`https://haupt-${n}.test/m-privat/`);
	});

	it('createEvent in einen schreibgeschützten Kalender wirft ReadOnlyError (→ 403)', async () => {
		const { conns } = setup();
		updateCalendarPref(user, 'a-familie', { writeDisabled: true });
		await expect(createEvent(user, conns, { ...input, calendarId: 'a-familie' })).rejects.toBeInstanceOf(ReadOnlyError);
		expect(puts).toEqual([]);
	});
});

describe('Workflows nur in der Hauptverbindung', () => {
	it('requirePrimary folgt der Hauptverbindung und scheitert ohne Verbindung', async () => {
		const { requirePrimary } = await import('$server/store/store');
		const { NotConfiguredError } = await import('$server/lib/workflowErrors');
		expect(() => requirePrimary(user)).toThrow(NotConfiguredError);
		const { main, extra } = setup();
		expect(requirePrimary(user).url).toBe(main.url);
		setPrimaryConnection(user, extra.id);
		expect(requirePrimary(user).url).toBe(extra.url);
	});
});
