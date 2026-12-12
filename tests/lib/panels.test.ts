// Regressionstest für den Event-REPORT in der Hauptansicht (C1, Spiegel zur
// Aufgaben-Seite): Kalender ohne VEVENT-Unterstützung sparen den Report.
import { describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavConnection } from '$lib/types';

const eventUrls: string[] = [];
const todoUrls: string[] = [];

/** Kalender mit nur VTODO-Unterstützung (z. B. Google-CalDAV-Aufgabenliste). */
const calendars: CalDavCalendar[] = [
	{
		id: 'todo-only',
		name: 'Nur Aufgaben',
		color: '#000',
		url: 'https://dav.test/todo-only/',
		writable: true,
		supportedComponents: ['VTODO']
	}
];

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async () => ({ home: 'https://dav.test/' }),
	listCalendars: async () => calendars,
	fetchCalendarIcs: async (_s: unknown, calendar: CalDavCalendar) => {
		eventUrls.push(calendar.url);
		return [];
	},
	fetchCalendarTodoIcs: async (_s: unknown, url: string) => {
		todoUrls.push(url);
		return [];
	}
}));

const { buildMainResponse } = await import('$server/lib/panels');

// Eigene Verbindungs-Fixtures (id/URL): der Panel-Cache ist prozessweit und
// schlüsselt die Kalenderauflösung nach Verbindung — andere Testdateien im
// selben Lauf (z. B. calendarSearch.test.ts) würden sonst dieselben
// Cache-Einträge mit ihren Kalendern liefern.
const connection: CalDavConnection = {
	id: 'conn-panels-test',
	name: 'V',
	url: 'https://panels.test/',
	username: 'u',
	password: 'p',
	role: 'primary',
	provider: 'generic'
};

describe('buildMainResponse (Kalender ohne VEVENT)', () => {
	it('spart den Event-REPORT für Kalender ohne VEVENT-Unterstützung', async () => {
		const res = await buildMainResponse('bench-user', [connection]);
		expect(res.configured).toBe(true);
		// Der Task-Report läuft (VTODO wird unterstützt), der Event-Report nicht.
		expect(todoUrls).toEqual(['https://dav.test/todo-only/']);
		expect(eventUrls).toEqual([]);
	});
});
