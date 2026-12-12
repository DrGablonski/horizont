// Tests für das Lesen von VEVENT/VTODO (ical.ts): Serien mit einzeln
// geänderten Vorkommen und den Erledigt-Status von Aufgaben.
import { describe, expect, it } from 'bun:test';
import type { CalDavCalendar } from '$lib/types';
import { icalToEventItems, icalToTaskItems } from '$server/caldav/ical';

const calendar = { id: 'cal', name: 'Test', color: '#000000', url: 'https://dav.example/cal/' } as CalDavCalendar;

function ics(...body: string[]): string {
	return ['BEGIN:VCALENDAR', 'VERSION:2.0', ...body, 'END:VCALENDAR'].join('\r\n');
}

describe('icalToEventItems – Serien mit RECURRENCE-ID', () => {
	const serie = ics(
		'BEGIN:VEVENT',
		'UID:serie',
		'SUMMARY:Serie',
		'DTSTART:20251201T090000Z',
		'DTEND:20251201T100000Z',
		'RRULE:FREQ=DAILY;COUNT=5',
		'END:VEVENT',
		'BEGIN:VEVENT',
		'UID:serie',
		'RECURRENCE-ID:20251203T090000Z',
		'SUMMARY:Verschoben',
		'DTSTART:20251203T140000Z',
		'DTEND:20251203T150000Z',
		'END:VEVENT'
	);
	const items = icalToEventItems([serie], calendar, Date.UTC(2025, 11, 1), Date.UTC(2025, 11, 10));

	it('gibt jedes Vorkommen genau einmal aus', () => {
		expect(items).toHaveLength(5);
		expect(new Set(items.map(i => i.id)).size).toBe(5);
	});

	it('übernimmt Zeit und Titel der Ausnahme', () => {
		const dec3 = items.filter(i => new Date(i.startMs).getUTCDate() === 3);
		expect(dec3).toHaveLength(1);
		expect(dec3[0].summary).toBe('Verschoben');
		expect(dec3[0].startMs).toBe(Date.UTC(2025, 11, 3, 14, 0));
	});

	it('zeigt eine Ausnahme ohne Serie in der Ressource trotzdem an', () => {
		const allein = ics(
			'BEGIN:VEVENT',
			'UID:nur-ausnahme',
			'RECURRENCE-ID:20251203T090000Z',
			'SUMMARY:Einzeln',
			'DTSTART:20251203T140000Z',
			'DTEND:20251203T150000Z',
			'END:VEVENT'
		);
		const res = icalToEventItems([allein], calendar, Date.UTC(2025, 11, 1), Date.UTC(2025, 11, 10));
		expect(res.map(i => i.summary)).toEqual(['Einzeln']);
	});
});

describe('icalToEventItems – recurring-Flag', () => {
	it('markiert jedes Vorkommen einer Serie als recurring', () => {
		const serie = ics(
			'BEGIN:VEVENT',
			'UID:s',
			'SUMMARY:Serie',
			'DTSTART:20251201T090000Z',
			'DTEND:20251201T100000Z',
			'RRULE:FREQ=DAILY;COUNT=3',
			'END:VEVENT'
		);
		const items = icalToEventItems([serie], calendar, Date.UTC(2025, 11, 1), Date.UTC(2025, 11, 10));
		expect(items).toHaveLength(3);
		expect(items.every(i => i.recurring === true)).toBe(true);
	});

	it('Einzeltermin → recurring false', () => {
		const einzeln = ics(
			'BEGIN:VEVENT',
			'UID:e',
			'SUMMARY:Einzeln',
			'DTSTART:20251202T090000Z',
			'DTEND:20251202T100000Z',
			'END:VEVENT'
		);
		const items = icalToEventItems([einzeln], calendar, Date.UTC(2025, 11, 1), Date.UTC(2025, 11, 10));
		expect(items).toHaveLength(1);
		expect(items[0].recurring).toBe(false);
	});

	it('verwaiste Ausnahme (RECURRENCE-ID ohne Serie) → recurring true', () => {
		const allein = ics(
			'BEGIN:VEVENT',
			'UID:x',
			'RECURRENCE-ID:20251203T090000Z',
			'SUMMARY:Ausnahme',
			'DTSTART:20251203T140000Z',
			'DTEND:20251203T150000Z',
			'END:VEVENT'
		);
		const items = icalToEventItems([allein], calendar, Date.UTC(2025, 11, 1), Date.UTC(2025, 11, 10));
		expect(items).toHaveLength(1);
		expect(items[0].recurring).toBe(true);
	});
});

describe('icalToTaskItems – Erledigt-Status', () => {
	it('wertet STATUS:COMPLETED ohne COMPLETED-Zeitpunkt als erledigt', () => {
		const t = icalToTaskItems(
			ics('BEGIN:VTODO', 'UID:t1', 'SUMMARY:Fertig', 'STATUS:COMPLETED', 'END:VTODO'),
			calendar
		);
		expect(t[0].completed).toBe(true);
	});

	it('lässt NEEDS-ACTION offen', () => {
		const t = icalToTaskItems(
			ics('BEGIN:VTODO', 'UID:t2', 'SUMMARY:Offen', 'STATUS:NEEDS-ACTION', 'END:VTODO'),
			calendar
		);
		expect(t[0].completed).toBe(false);
	});
});
