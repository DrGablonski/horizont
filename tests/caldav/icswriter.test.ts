// Tests für die ICS-Erzeugung/-Aktualisierung (icswriter.ts). Alle Assertions
// orientieren sich am realen Verhalten (Zeitpunkte in UTC mit Z, kein SEQUENCE-
// Bump, PRIORITY nur als Lösch-Fallback bei Kategorie-Änderung).
import { describe, expect, it } from 'bun:test';
import { msFromKey } from '$lib/dates';
import type { EventRecurrence } from '$lib/types';
import {
	addOneDayToKey,
	buildEventIcs,
	buildTaskIcs,
	foldIcs,
	RecurringEventError,
	timeFromMs,
	unfold,
	updateEventIcs,
	updateTaskIcs
} from '$server/caldav/icswriter';

/** Epoch ms aus einer UTC-Zeitangabe (unabhängig von der Zeitzone des Testlaufs). */
function utcMs(y: number, mo: number, d: number, h: number, mi: number): number {
	return Date.UTC(y, mo - 1, d, h, mi, 0);
}

/** Aufspalten in Zeilen (nach Unfold), damit Assertions gegen Einzelzeilen laufen. */
function lines(ics: string): string[] {
	return unfold(ics).split('\r\n');
}

describe('buildEventIcs – mit Zeiten (UTC)', () => {
	const ms = utcMs(2025, 3, 1, 10, 0);
	const built = buildEventIcs('uid-1@test', {
		summary: 'Test & Termin',
		description: 'Ein Text',
		allDay: false,
		startMs: ms,
		endMs: ms + 3600_000
	});

	it('erhält UID, SUMMARY, DTSTART/DTEND im Roundtrip', () => {
		const l = lines(built.ics);
		expect(built.uid).toBe('uid-1@test');
		expect(l).toContain('UID:uid-1@test');
		expect(l).toContain('SUMMARY:Test & Termin');
		expect(l).toContain('DTSTART:20250301T100000Z');
		expect(l).toContain('DTEND:20250301T110000Z');
		expect(l).toContain('DESCRIPTION:Ein Text');
		expect(l[0]).toBe('BEGIN:VCALENDAR');
		expect(l[l.length - 1]).toBe('END:VCALENDAR');
		expect(l).toContain('VERSION:2.0');
	});

	it('schreibt Zeiten in UTC und ohne TZID', () => {
		expect(built.ics).toMatch(/DTSTART:\d{8}T\d{6}Z/);
		expect(built.ics).not.toContain('TZID');
	});

	it('verwirft leere/Whitespace-Optionalfelder', () => {
		const b = buildEventIcs('u2', {
			summary: 'S',
			location: '   ',
			description: '',
			allDay: false,
			startMs: ms,
			endMs: ms + 60_000
		});
		const l = lines(b.ics);
		expect(l.some(l => l.startsWith('LOCATION'))).toBe(false);
		expect(l.some(l => l.startsWith('DESCRIPTION'))).toBe(false);
	});
});

describe('buildEventIcs – ganztägig', () => {
	it('nutzt VALUE=DATE und exklusives DTEND = Folgetag', () => {
		const b = buildEventIcs('uid-ad', {
			summary: 'Ganztag',
			allDay: true,
			dayKey: '2025-03-01',
			endDateKey: '2025-03-02'
		});
		const l = lines(b.ics);
		expect(l).toContain('DTSTART;VALUE=DATE:20250301');
		expect(l).toContain('DTEND;VALUE=DATE:20250303');
	});

	it('nutzt ohne endDateKey denselben Tag (DTEND = Tag + 1)', () => {
		const b = buildEventIcs('uid-ad2', { summary: 'Eintägig', allDay: true, dayKey: '2025-03-01' });
		expect(lines(b.ics)).toContain('DTEND;VALUE=DATE:20250302');
	});
});

describe('updateEventIcs', () => {
	const ms = utcMs(2025, 3, 1, 10, 0);
	const base = buildEventIcs('uid-1@test', {
		summary: 'Alt',
		description: 'Text',
		allDay: false,
		startMs: ms,
		endMs: ms + 3600_000
	}).ics;

	it('hält die UID und aktualisiert Felder', () => {
		const up = updateEventIcs(base, 'uid-1@test', {
			summary: 'Neu',
			description: 'Text',
			allDay: false,
			startMs: ms,
			endMs: ms + 7200_000
		});
		const l = lines(up.ics);
		expect(up.uid).toBe('uid-1@test');
		expect(l).toContain('UID:uid-1@test');
		expect(l).toContain('SUMMARY:Neu');
		expect(l).toContain('DTEND:20250301T120000Z');
	});

	it('setzt KEIN SEQUENCE (Aktualisierungen laufen über If-Match/ETag)', () => {
		const up = updateEventIcs(base, 'uid-1@test', {
			summary: 'Neu',
			allDay: false,
			startMs: ms,
			endMs: ms + 3600_000
		});
		expect(unfold(up.ics)).not.toContain('SEQUENCE');
	});

	it('behält optionale Felder, die bei Updates nicht mitgegeben werden', () => {
		// Clients, die DESCRIPTION nicht kennen (z. B. die Apps), dürfen Notizen
		// aus Web oder CalDAV nicht löschen.
		const up = updateEventIcs(base, 'uid-1@test', {
			summary: 'Neu',
			allDay: false,
			startMs: ms,
			endMs: ms + 3600_000
		});
		expect(lines(up.ics)).toContain('DESCRIPTION:Text');
	});

	it('entfernt optionale Felder bei leerem String', () => {
		const up = updateEventIcs(base, 'uid-1@test', {
			summary: 'Neu',
			description: '',
			allDay: false,
			startMs: ms,
			endMs: ms + 3600_000
		});
		expect(lines(up.ics).some(l => l.startsWith('DESCRIPTION'))).toBe(false);
	});

	it('behält ohne endMs die bisherige Dauer', () => {
		const up = updateEventIcs(base, 'uid-1@test', {
			summary: 'Verschoben',
			allDay: false,
			startMs: ms + 2 * 3600_000
		});
		const l = lines(up.ics);
		expect(l).toContain('DTSTART:20250301T120000Z');
		expect(l).toContain('DTEND:20250301T130000Z');
	});

	it('behält ohne endDateKey die Länge eines mehrtägigen Ganztagstermins', () => {
		const urlaub = buildEventIcs('urlaub', {
			summary: 'Urlaub',
			allDay: true,
			dayKey: '2025-03-01',
			endDateKey: '2025-03-05'
		}).ics;
		const up = updateEventIcs(urlaub, 'urlaub', { summary: 'Urlaub!', allDay: true, dayKey: '2025-03-01' });
		const l = lines(up.ics);
		expect(l).toContain('DTSTART;VALUE=DATE:20250301');
		expect(l).toContain('DTEND;VALUE=DATE:20250306');
	});

	it('entfernt beim Bearbeiten eine alte TZID und DURATION', () => {
		const fremd = [
			'BEGIN:VCALENDAR',
			'VERSION:2.0',
			'BEGIN:VEVENT',
			'UID:ny',
			'SUMMARY:New York',
			'DTSTART;TZID=America/New_York:20251202T090000',
			'DURATION:PT1H',
			'END:VEVENT',
			'END:VCALENDAR'
		].join('\r\n');
		const start = utcMs(2025, 12, 2, 14, 0);
		const up = updateEventIcs(fremd, 'ny', { summary: 'NY', allDay: false, startMs: start, endMs: start + 3600_000 });
		const text = unfold(up.ics);
		expect(text).not.toContain('TZID');
		expect(text).not.toContain('DURATION');
		expect(lines(up.ics)).toContain('DTSTART:20251202T140000Z');
	});

	it('wechselt sauber zwischen ganztägig und mit Uhrzeit', () => {
		const up = updateEventIcs(base, 'uid-1@test', { summary: 'Ganztag', allDay: true, dayKey: '2025-03-01' });
		const l = lines(up.ics);
		expect(l).toContain('DTSTART;VALUE=DATE:20250301');
		expect(l).toContain('DTEND;VALUE=DATE:20250302');
	});

	it('verweigert Änderungen an Wiederholungsterminen', () => {
		const serie = [
			'BEGIN:VCALENDAR',
			'VERSION:2.0',
			'BEGIN:VEVENT',
			'UID:serie',
			'SUMMARY:Jour fixe',
			'DTSTART:20250106T090000Z',
			'DTEND:20250106T100000Z',
			'RRULE:FREQ=WEEKLY',
			'END:VEVENT',
			'END:VCALENDAR'
		].join('\r\n');
		expect(() =>
			updateEventIcs(serie, 'serie', { summary: 'X', allDay: false, startMs: ms, endMs: ms + 3600_000 })
		).toThrow(RecurringEventError);
	});

	it('ergänzt ein neues VEVENT, wenn die UID nicht gefunden wird', () => {
		const up = updateEventIcs(base, 'anderer-uid', {
			summary: 'Zusatz',
			allDay: false,
			startMs: ms,
			endMs: ms + 3600_000
		});
		const text = unfold(up.ics);
		expect(text).toContain('UID:uid-1@test');
		expect(text).toContain('UID:anderer-uid');
		expect(text.match(/BEGIN:VEVENT/g)).toHaveLength(2);
	});
});

describe('buildEventIcs – Serie (RRULE)', () => {
	const start = utcMs(2025, 3, 1, 10, 0);

	it('schreibt RRULE:FREQ für jedes Wiederholungs-Intervall', () => {
		const expected: [EventRecurrence, string][] = [
			['daily', 'DAILY'],
			['weekly', 'WEEKLY'],
			['monthly', 'MONTHLY'],
			['yearly', 'YEARLY']
		];
		for (const [rec, freq] of expected) {
			const built = buildEventIcs(`uid-${rec}`, {
				summary: 'S',
				allDay: false,
				startMs: start,
				endMs: start + 3_600_000,
				recurrence: rec
			});
			expect(lines(built.ics)).toContain(`RRULE:FREQ=${freq}`);
		}
	});

	it('lässt RRULE weg, wenn keine Wiederholung angegeben ist', () => {
		const built = buildEventIcs('uid-einfach', {
			summary: 'S',
			allDay: false,
			startMs: start,
			endMs: start + 3_600_000
		});
		expect(lines(built.ics).some(l => l.startsWith('RRULE'))).toBe(false);
	});
});

describe('updateEventIcs – Vorkommen einer Serie (RECURRENCE-ID)', () => {
	const serie = [
		'BEGIN:VCALENDAR',
		'VERSION:2.0',
		'BEGIN:VEVENT',
		'UID:serie',
		'SUMMARY:Jour fixe',
		'DTSTART:20250106T090000Z',
		'DTEND:20250106T100000Z',
		'RRULE:FREQ=WEEKLY',
		'END:VEVENT',
		'END:VCALENDAR'
	].join('\r\n');
	// Zweites Vorkommen der wöchentlichen Serie (Serienbeginn: 06.01. 09:00 UTC).
	const zweites = utcMs(2025, 1, 13, 9, 0);

	it('schreibt das genannte Vorkommen als Ausnahme; die Serie bleibt verankert', () => {
		const up = updateEventIcs(serie, 'serie', {
			summary: 'Jour fixe (verschoben)',
			allDay: false,
			startMs: zweites,
			endMs: zweites + 3_600_000,
			occurrenceMs: zweites
		});
		const l = lines(up.ics);
		expect(up.ics.match(/BEGIN:VEVENT/g)).toHaveLength(2);
		expect(l).toContain('RECURRENCE-ID:20250113T090000Z');
		expect(l).toContain('DTSTART:20250113T090000Z');
		expect(l).toContain('DTEND:20250113T100000Z');
		expect(l).toContain('SUMMARY:Jour fixe (verschoben)');
		// Master unverändert: eigene Zeiten + RRULE + Alter Titel.
		expect(l).toContain('RRULE:FREQ=WEEKLY');
		expect(l).toContain('DTSTART:20250106T090000Z');
		expect(l).toContain('SUMMARY:Jour fixe');
	});

	it('übernimmt die Dauer der Serie, wenn endMs fehlt', () => {
		const up = updateEventIcs(serie, 'serie', {
			summary: 'X',
			allDay: false,
			startMs: zweites,
			occurrenceMs: zweites
		});
		const l = lines(up.ics);
		expect(l).toContain('DTSTART:20250113T090000Z');
		expect(l).toContain('DTEND:20250113T100000Z');
		expect(up.fields.endMs).toBe(zweites + 3_600_000);
	});

	it('auch das erste Vorkommen wird zur Ausnahme (Serienbeginn wandert nicht)', () => {
		const up = updateEventIcs(serie, 'serie', {
			summary: 'X',
			allDay: false,
			startMs: utcMs(2025, 1, 6, 10, 0),
			endMs: utcMs(2025, 1, 6, 11, 0),
			occurrenceMs: utcMs(2025, 1, 6, 9, 0)
		});
		const l = lines(up.ics);
		expect(l).toContain('RECURRENCE-ID:20250106T090000Z');
		// Nur der Master trägt die RRULE — die Ausnahme nicht.
		expect(l.filter(x => x === 'RRULE:FREQ=WEEKLY')).toHaveLength(1);
		expect(up.ics.match(/BEGIN:VEVENT/g)).toHaveLength(2);
	});

	it('erneute Änderung desselben Vorkommens aktualisiert die Ausnahme statt sie zu duplizieren', () => {
		const input = {
			summary: 'A',
			allDay: false as const,
			startMs: zweites,
			endMs: zweites + 3_600_000,
			occurrenceMs: zweites
		};
		const first = updateEventIcs(serie, 'serie', input);
		const second = updateEventIcs(first.ics, 'serie', { ...input, summary: 'B' });
		expect(second.ics.match(/BEGIN:VEVENT/g)).toHaveLength(2);
		const l = lines(second.ics);
		expect(l.filter(x => x.startsWith('SUMMARY:'))).toEqual(['SUMMARY:Jour fixe', 'SUMMARY:B']);
		expect(l.filter(x => x.startsWith('RECURRENCE-ID:'))).toHaveLength(1);
	});

	it('ganztägige Serie: RECURRENCE-ID und DTSTART als VALUE=DATE', () => {
		const serieTag = [
			'BEGIN:VCALENDAR',
			'VERSION:2.0',
			'BEGIN:VEVENT',
			'UID:serie-tag',
			'SUMMARY:Jour',
			'DTSTART;VALUE=DATE:20250106',
			'DTEND;VALUE=DATE:20250107',
			'RRULE:FREQ=WEEKLY',
			'END:VEVENT',
			'END:VCALENDAR'
		].join('\r\n');
		const up = updateEventIcs(serieTag, 'serie-tag', {
			summary: 'X',
			allDay: true,
			dayKey: '2025-01-13',
			occurrenceMs: msFromKey('2025-01-13')
		});
		const l = lines(up.ics);
		expect(l).toContain('RECURRENCE-ID;VALUE=DATE:20250113');
		expect(l).toContain('DTSTART;VALUE=DATE:20250113');
		expect(l).toContain('DTEND;VALUE=DATE:20250114');
	});
});

describe('buildTaskIcs', () => {
	it('setzt UID, SUMMARY, DUE als Datum und CATEGORIES', () => {
		const b = buildTaskIcs('t-1', {
			summary: 'Einkauf',
			due: { kind: 'date', key: '2025-04-02' },
			category: 'Arbeit'
		});
		const l = lines(b.ics);
		expect(l).toContain('BEGIN:VTODO');
		expect(l).toContain('UID:t-1');
		expect(l).toContain('SUMMARY:Einkauf');
		expect(l).toContain('DUE;VALUE=DATE:20250402');
		expect(l).toContain('CATEGORIES:Arbeit');
		// Der Builder selbst setzt keine PRIORITY.
		expect(l.some(l => l.startsWith('PRIORITY'))).toBe(false);
	});

	it('schreibt COMPLETED nur bei completed=true', () => {
		const offen = buildTaskIcs('t-2', { summary: 'Offen', completed: false });
		expect(lines(offen.ics).some(l => l.startsWith('COMPLETED'))).toBe(false);
		const fertig = buildTaskIcs('t-3', { summary: 'Fertig', completed: true });
		expect(lines(fertig.ics).some(l => l.startsWith('COMPLETED'))).toBe(true);
	});

	it('setzt STATUS und PERCENT-COMPLETE passend zu COMPLETED', () => {
		const fertig = lines(buildTaskIcs('t-s1', { summary: 'F', completed: true }).ics);
		expect(fertig).toContain('STATUS:COMPLETED');
		expect(fertig).toContain('PERCENT-COMPLETE:100');
		expect(fertig.some(l => /^COMPLETED:\d{8}T\d{6}Z$/.test(l))).toBe(true);
		const wieder = lines(
			updateTaskIcs(buildTaskIcs('t-s2', { summary: 'F', completed: true }).ics, 't-s2', { completed: false }).ics
		);
		expect(wieder).toContain('STATUS:NEEDS-ACTION');
		expect(wieder.some(l => l.startsWith('COMPLETED') || l.startsWith('PERCENT-COMPLETE'))).toBe(false);
	});

	it('setzt DUE als UTC-Zeitpunkt bzw. entfernt kind „none" DUE', () => {
		const zeit = buildTaskIcs('t-4', { summary: 'S', due: { kind: 'time', ms: utcMs(2025, 5, 1, 18, 30) } });
		expect(lines(zeit.ics)).toContain('DUE:20250501T183000Z');
		const ohne = buildTaskIcs('t-5', { summary: 'S', due: { kind: 'none' } });
		expect(lines(ohne.ics).some(l => l.startsWith('DUE'))).toBe(false);
	});
});

describe('updateTaskIcs', () => {
	function seed(): string {
		const ics = buildTaskIcs('t-10', {
			summary: 'Alt',
			description: 'Notiz',
			completed: true,
			due: { kind: 'date', key: '2025-04-02' },
			category: 'Arbeit'
		}).ics;
		// PRIORITY manuell einschleusen (Kategorie-Fallback aus Altbestand)
		return ics.replace('END:VTODO', 'PRIORITY:3\r\nEND:VTODO');
	}

	it('ändert nur angegebene Felder (patch.summary allein)', () => {
		const up = updateTaskIcs(seed(), 't-10', { summary: 'Neu' });
		const l = lines(up.ics);
		expect(l).toContain('UID:t-10');
		expect(l).toContain('SUMMARY:Neu');
		expect(l).toContain('DESCRIPTION:Notiz');
		expect(l).toContain('CATEGORIES:Arbeit');
		expect(l).toContain('PRIORITY:3'); // categories nicht angefasst → PRIORITY bleibt
	});

	it('ersetzt die Kategorie und entfernt dabei PRIORITY', () => {
		const up = updateTaskIcs(seed(), 't-10', { category: 'Privat' });
		const l = lines(up.ics);
		expect(l).toContain('CATEGORIES:Privat');
		expect(l.some(l => l.startsWith('PRIORITY'))).toBe(false);
	});

	it('entfernt Kategorie und PRIORITY bei category=null', () => {
		const up = updateTaskIcs(seed(), 't-10', { category: null });
		const l = lines(up.ics);
		expect(l.some(l => l.startsWith('CATEGORIES'))).toBe(false);
		expect(l.some(l => l.startsWith('PRIORITY'))).toBe(false);
	});

	it('entfernt COMPLETED bei completed=false und DUE bei due.kind=none', () => {
		const up = updateTaskIcs(seed(), 't-10', { completed: false, due: { kind: 'none' } });
		const l = lines(up.ics);
		expect(l.some(l => l.startsWith('COMPLETED'))).toBe(false);
		expect(l.some(l => l.startsWith('DUE'))).toBe(false);
	});

	it('ergänzt ein neues VTODO bei unbekannter UID', () => {
		const up = updateTaskIcs(seed(), 'neu-uid', { summary: 'Neues Task' });
		const text = unfold(up.ics);
		expect(text).toContain('UID:t-10');
		expect(text).toContain('UID:neu-uid');
		expect(text.match(/BEGIN:VTODO/g)).toHaveLength(2);
	});
});

describe('foldIcs/unfold (RFC 5545 §3.1)', () => {
	it('faltet Zeilen über 75 Oktett und entblättert sauber', () => {
		const lang = 'SUMMARY:' + 'x'.repeat(200);
		const gefaltet = foldIcs(lang);
		expect(gefaltet).toContain('\r\n ');
		for (const zeile of gefaltet.split('\r\n')) {
			expect(Buffer.byteLength(zeile, 'utf8')).toBeLessThanOrEqual(75);
		}
		expect(unfold(gefaltet)).toBe(lang);
	});

	it('faltet byte-bewusst bei Mehrbyte-Zeichen', () => {
		const lang = 'SUMMARY:' + 'ä'.repeat(80); // 8 + 160 Bytes, aber 88 Code Units
		const gefaltet = foldIcs(lang);
		expect(gefaltet).not.toContain('\ufffd'); // kein abgeschnittenes Teilzeichen
		for (const zeile of gefaltet.split('\r\n')) {
			expect(Buffer.byteLength(zeile, 'utf8')).toBeLessThanOrEqual(75);
		}
		expect(unfold(gefaltet)).toBe(lang);
	});

	it('lässt kurze Zeilen unverändert', () => {
		expect(foldIcs('SUMMARY:Kurz')).toBe('SUMMARY:Kurz');
		expect(foldIcs('SUMMARY:' + 'x'.repeat(67))).toBe('SUMMARY:' + 'x'.repeat(67)); // exakt 75
	});

	it('entfaltet LF-basierte CRLF-Faltungen (Toleranz gegenüber Servern)', () => {
		expect(unfold('SUMMARY:Ab\r\n cd')).toBe('SUMMARY:Abcd');
		expect(unfold('SUMMARY:Ab\n cd')).toBe('SUMMARY:Abcd');
	});
});

describe('Zeit-Helfer', () => {
	it('addOneDayToKey über Monats- und Jahresgrenzen inkl. Schaltjahr', () => {
		expect(addOneDayToKey('2025-01-31')).toBe('2025-02-01');
		expect(addOneDayToKey('2025-12-31')).toBe('2026-01-01');
		expect(addOneDayToKey('2024-02-28')).toBe('2024-02-29');
	});

	it('timeFromMs liefert eine UTC-Zeit', () => {
		const t = timeFromMs(utcMs(2025, 6, 15, 8, 45));
		expect(t.zone?.tzid).toBe('UTC');
		expect(t.year).toBe(2025);
		expect(t.month).toBe(6);
		expect(t.day).toBe(15);
		expect(t.hour).toBe(8);
		expect(t.minute).toBe(45);
	});
});
