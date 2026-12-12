import { expect, it } from 'bun:test';
import { icalToEventItems } from '$server/caldav/ical';
import { updateEventIcs } from '$server/caldav/icswriter';

const ics = `BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:STANDARD
DTSTART:19701025T030000
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
BEGIN:DAYLIGHT
DTSTART:19700329T020000
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
END:VTIMEZONE
BEGIN:VEVENT
UID:s1
SUMMARY:Serie
DTSTART;TZID=Europe/Berlin:20270104T100000
DTEND;TZID=Europe/Berlin:20270104T110000
RRULE:FREQ=WEEKLY;COUNT=4
END:VEVENT
END:VCALENDAR`.replace(/\n/g, '\r\n');
// Ausnahme (RECURRENCE-ID) auf eine Serie mit TZID: muss das Vorkommen ersetzen, nicht verdoppeln.
it('ändert ein Vorkommen einer Serie mit Zeitzone genau einmal', () => {
	const cal = { id: 'c', name: 'c', color: '#000', url: 'x', writable: true } as any;
	const before = icalToEventItems([ics], cal, 0, 2e12);
	const occ = before[1];
	const up = updateEventIcs(ics, 's1', {
		summary: 'Geändert',
		allDay: false,
		startMs: occ.startMs + 3600_000,
		occurrenceMs: occ.startMs
	} as any);
	const after = icalToEventItems([up.ics], cal, 0, 2e12);
	expect(after.length).toBe(4);
	expect(after.filter(e => e.summary === 'Geändert').length).toBe(1);
});
