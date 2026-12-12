// Wiederholungen im Schreibpfad (write.ts): createEvent schreibt RRULE und
// kennzeichnet das Ergebnis als Serie; mutateEvent ändert ein einzelnes
// Vorkommen einer Serie per occurrenceMs (RECURRENCE-ID-Ausnahme) und liefert
// recurring=true. Der CalDAV-Client ist durch Fixtures ersetzt.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavConnection } from '$lib/types';

/** Jede geschriebene ICS-Ressource (putIcs-Mitschnitt). */
const written: { url: string; ics: string; etag?: string }[] = [];

const calendar: CalDavCalendar = {
	id: 'privat',
	name: 'Privat',
	color: '#000000',
	url: 'https://dav.test/privat/',
	writable: true
};

/** Bestehende wöchentliche Serie (Serienbeginn: 05.01.2026 09:00 UTC). */
const serieIcs = [
	'BEGIN:VCALENDAR',
	'VERSION:2.0',
	'BEGIN:VEVENT',
	'UID:serie-uid',
	'SUMMARY:Training',
	'DTSTART:20260105T090000Z',
	'DTEND:20260105T100000Z',
	'RRULE:FREQ=WEEKLY',
	'END:VEVENT',
	'END:VCALENDAR'
].join('\r\n');

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async () => ({ home: 'https://dav.test/' }),
	listCalendars: async () => [calendar],
	putIcs: async (_s: unknown, url: string, ics: string, etag?: string) => {
		written.push({ url, ics, etag });
	},
	findObjectByUid: async () => ({
		url: 'https://dav.test/privat/serie-uid.ics',
		etag: '"e1"',
		ics: serieIcs
	})
}));

const { createEvent, mutateEvent, ValidationError } = await import('$server/lib/write');
const { RecurringEventError, unfold } = await import('$server/caldav/icswriter');

// Eigene Verbindungs-Fixture: der Panel-Cache ist prozessweit und die
// Kalenderauflösung nach Verbindung geschlüsselt (siehe panels.test.ts).
const connection: CalDavConnection = {
	id: 'conn-rec',
	name: 'V',
	url: 'https://dav.test/',
	username: 'u',
	password: 'p',
	role: 'primary',
	provider: 'generic'
};

/** Zweites Vorkommen der Serie: 12.01.2026 09:00 UTC. */
const zweitesVorkommen = Date.UTC(2026, 0, 12, 9, 0);

beforeEach(() => {
	written.length = 0;
});

describe('createEvent – Wiederholung', () => {
	it('schreibt RRULE:FREQ und liefert recurring=true', async () => {
		const start = Date.UTC(2026, 0, 5, 9);
		const res = await createEvent('rec-user-1', [connection], {
			summary: 'Training',
			allDay: false,
			startMs: start,
			endMs: start + 3_600_000,
			recurrence: 'weekly'
		});
		expect(res.recurring).toBe(true);
		expect(res.summary).toBe('Training');
		const last = written.at(-1);
		expect(last).toBeDefined();
		expect(unfold(last!.ics)).toContain('RRULE:FREQ=WEEKLY');
	});

	it('Einzeltermin ohne RRULE, recurring=false', async () => {
		const start = Date.UTC(2026, 0, 5, 9);
		const res = await createEvent('rec-user-2', [connection], {
			summary: 'Einmalig',
			allDay: false,
			startMs: start,
			endMs: start + 3_600_000
		});
		expect(res.recurring).toBe(false);
		expect(unfold(written.at(-1)!.ics)).not.toContain('RRULE');
	});

	it('lehnt eine ungültige Wiederholung ab', async () => {
		const start = Date.UTC(2026, 0, 5, 9);
		await expect(
			createEvent('rec-user-3', [connection], {
				summary: 'X',
				allDay: false,
				startMs: start,
				endMs: start + 3_600_000,
				recurrence: 'stündlich' as never
			})
		).rejects.toThrow(ValidationError);
		expect(written).toHaveLength(0);
	});
});

describe('mutateEvent – Vorkommen einer Serie', () => {
	it('ohne occurrenceMs: RecurringEventError (409er Fehlerpfad)', async () => {
		await expect(
			mutateEvent('rec-user-4', [connection], 'privat', 'serie-uid', {
				summary: 'Training',
				allDay: false,
				startMs: zweitesVorkommen,
				endMs: zweitesVorkommen + 3_600_000
			})
		).rejects.toThrow(RecurringEventError);
		expect(written).toHaveLength(0);
	});

	it('mit occurrenceMs: RECURRENCE-ID-Ausnahme, Ergebnis recurring=true', async () => {
		const res = await mutateEvent('rec-user-5', [connection], 'privat', 'serie-uid', {
			summary: 'Training verschoben',
			allDay: false,
			startMs: zweitesVorkommen,
			endMs: zweitesVorkommen + 3_600_000,
			occurrenceMs: zweitesVorkommen
		});
		expect(res.recurring).toBe(true);
		expect(res.summary).toBe('Training verschoben');
		expect(res.startMs).toBe(zweitesVorkommen);
		const last = written.at(-1)!;
		expect(last.etag).toBe('"e1"');
		const text = unfold(last.ics);
		expect(text).toContain('RECURRENCE-ID:20260112T090000Z');
		expect(text).toContain('SUMMARY:Training verschoben');
		// Serie bleibt unangetastet: Master mit RRULE weiterhin vorhanden.
		expect(text).toContain('RRULE:FREQ=WEEKLY');
		expect(text.match(/BEGIN:VEVENT/g)).toHaveLength(2);
	});
});
