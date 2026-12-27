import { describe, expect, it } from 'bun:test';
import { msFromKey } from '$lib/dates';
import {
	calendarsFor,
	draft,
	eventInput,
	moveMonth,
	sortEntries,
	suggested,
	taskInput,
	weekDays
} from '$lib/desktop/entries';
import type { CalendarView, EventRecord, TimelineTask } from '$lib/types';

const calendar: CalendarView = {
	id: 'privat',
	name: 'Privat',
	url: 'https://dav.invalid/privat/',
	connectionId: 'quelle',
	color: '#102030',
	colorOverride: null,
	hidden: false,
	order: null,
	isDefault: false,
	role: 'primary',
	writable: true,
	writeDisabled: false,
	supportedComponents: ['VTODO', 'VEVENT']
};

const appointment: EventRecord = {
	calendarId: calendar.id,
	calendarName: calendar.name,
	calendarColor: calendar.color,
	id: '1',
	uid: '1',
	summary: 'Wochenende',
	allDay: true,
	startMs: msFromKey('2027-03-27'),
	endMs: msFromKey('2027-03-29')
};

describe('Desktop-Kalender', () => {
	it('blättert vom Monatsende aus auch in kurze Monate', () => {
		expect(moveMonth('2028-01-31', 1)).toBe('2028-02-29');
		expect(moveMonth('2027-03-31', -1)).toBe('2027-02-28');
		expect(moveMonth('2027-01-31', -1)).toBe('2026-12-31');
	});

	it('zeigt Montag bis Sonntag über den Jahreswechsel', () => {
		const days = weekDays('2027-01-01');
		expect(days).toHaveLength(7);
		expect(days[0]).toBe('2026-12-28');
		expect(days[6]).toBe('2027-01-03');
	});

	it('erhält den letzten inklusiven Tag bei ganztägigen Terminen', () => {
		const item = draft('2027-01-01', '', appointment);
		expect(eventInput(item)).toMatchObject({ dayKey: '2027-03-27', endDateKey: '2027-03-28' });
	});

	it('erhält exakte Terminzeiten beim Ändern des Titels', () => {
		const item = {
			...appointment,
			allDay: false,
			startMs: new Date(2027, 0, 3, 10, 0, 10).getTime(),
			endMs: new Date(2027, 0, 3, 10, 0, 40).getTime()
		};
		const original = draft('2027-01-03', '', item);
		const changed = { ...original, summary: 'Besprechung' };
		expect(eventInput(changed, { ...item, draft: original })).toMatchObject({
			summary: 'Besprechung',
			startMs: item.startMs,
			endMs: item.endMs
		});
	});

	it('legt abends ein einstündiges Zeitfenster über Mitternacht an', () => {
		const d = draft('2027-01-31', '23:30');
		d.summary = 'Nachtzug';
		expect(d.endDay).toBe('2027-02-01');
		expect(d.endTime).toBe('00:30');
		d.endDay = d.day;
		expect(() => eventInput(d)).toThrow('Ende');
	});

	it('unterscheidet fehlende, ganztägige und minutengenaue Fälligkeit', () => {
		const d = draft('2027-02-05');
		d.summary = 'Buch zurückgeben';
		expect(taskInput(d).due).toEqual({ kind: 'date', key: d.day });
		d.time = '15:30';
		expect(taskInput(d).due).toEqual({ kind: 'time', ms: new Date(2027, 1, 5, 15, 30).getTime() });
		d.day = '';
		expect(taskInput(d).due).toEqual({ kind: 'none' });
	});

	it('bevorzugt nur geeignete Ziele und verlangt bei Mehrdeutigkeit eine Auswahl', () => {
		const second = { ...calendar, id: 'arbeit', supportedComponents: ['VEVENT'] };
		const sources = [calendar, second, { ...calendar, hidden: true }, { ...calendar, writeDisabled: true }];
		expect(suggested(calendarsFor(sources, true))).toBe(calendar);
		expect(suggested(calendarsFor(sources, false))).toBeUndefined();
		expect(suggested([calendar, { ...second, isDefault: true }])?.id).toBe('arbeit');
	});

	it('stellt überfällige Aufgaben vor Termine und undatierte Aufgaben ans Ende', () => {
		const task: TimelineTask = { ...appointment, kind: 'task', completed: false };
		const late = { ...task, overdue: true };
		const timed = { ...appointment, allDay: false };
		const due = { ...task, dueKey: '2027-03-27' };
		expect(sortEntries([task, timed, late, due, appointment])).toEqual([late, appointment, timed, due, task]);
	});
});
