// Monatsansicht (scope=month) und Suche (scope=search) der nativen Kalender.
import { describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavConnection, Workflow } from '$lib/types';
import { addDaysMs, msFromKey, todayKey, toIcsUtc } from '$lib/dates';

const calendars: CalDavCalendar[] = [
	{ id: 'privat', name: 'Privat', color: '#00f', url: 'https://dav.test/privat/', writable: true }
];

function vevent(uid: string, summary: string, startMs: number, extra = ''): string {
	return [
		'BEGIN:VCALENDAR',
		'VERSION:2.0',
		'BEGIN:VEVENT',
		`UID:${uid}`,
		`SUMMARY:${summary}`,
		`DTSTART:${toIcsUtc(startMs)}`,
		`DTEND:${toIcsUtc(startMs + 3_600_000)}`,
		extra,
		'END:VEVENT',
		'END:VCALENDAR'
	]
		.filter(Boolean)
		.join('\r\n');
}

const today = msFromKey(todayKey());
const inHundredDays = addDaysMs(today, 100) + 10 * 3_600_000;
const ics = [
	vevent('fern', 'Zahnarzt Kontrolle', inHundredDays),
	vevent('nah', 'Übung Gitarre', today + 12 * 3_600_000)
];

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async () => ({ home: 'https://dav.test/' }),
	listCalendars: async () => calendars,
	fetchCalendarIcs: async () => ics,
	fetchCalendarTodoIcs: async () => []
}));

const { buildCalendarMonthResponse, buildSearchResponse, matchesQuery, searchTerms } = await import(
	'$server/lib/panels'
);

const connection: CalDavConnection = {
	id: 'conn1',
	name: 'V',
	url: 'https://dav.test/',
	username: 'u',
	password: 'p',
	role: 'primary',
	provider: 'generic'
};

const workflow: Workflow = {
	id: 'wf1',
	title: 'Umzug',
	notes: '',
	createdAt: 0,
	updatedAt: 0,
	completedAt: null,
	activeStepId: null,
	steps: [{ id: 's1', title: 'Zahnarzt ummelden', done: false, completedAt: null }],
	progress: 0
};

describe('Suche', () => {
	it('ignoriert Groß/klein und Akzente, alle Wörter müssen passen', () => {
		const terms = searchTerms('  uebung  GITARRE ');
		expect(terms).toEqual(['uebung', 'gitarre']);
		expect(matchesQuery(searchTerms('ubung gitarre'), 'Übung Gitarre')).toBe(true);
		expect(matchesQuery(searchTerms('ubung klavier'), 'Übung Gitarre')).toBe(false);
	});

	it('findet Termine weit in der Zukunft und Workflows über Schritte', async () => {
		const res = await buildSearchResponse('search-user', [connection], 'zahnarzt', [workflow]);
		expect(res.events.map((e) => e.uid)).toEqual(['fern']);
		expect(res.workflows.map((w) => w.id)).toEqual(['wf1']);
		expect(res.error).toBeUndefined();
	});

	it('leere Anfrage liefert nichts', async () => {
		const res = await buildSearchResponse('search-user', [connection], '   ', [workflow]);
		expect(res).toEqual({ events: [], workflows: [] });
	});
});

describe('buildCalendarMonthResponse', () => {
	it('liefert beliebige Monate außerhalb der Timeline (hier +100 Tage)', async () => {
		const d = new Date(inHundredDays);
		const monthKey = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
		const res = await buildCalendarMonthResponse('month-user', [connection], monthKey);
		expect(res.monthKey).toBe(monthKey);
		expect(res.canPrev && res.canNext).toBe(true);
		const uids = res.days.flatMap((g) => g.events.map((e) => e.uid));
		expect(uids).toContain('fern');
	});

	it('fällt bei ungültigem Monat auf den aktuellen Monat zurück', async () => {
		const res = await buildCalendarMonthResponse('month-user', [connection], '2025-13');
		expect(res.monthKey).toBe(todayKey().slice(0, 7));
	});
});
