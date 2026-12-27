import { dayKey, dayLabel, msFromKey, shiftDayKey, shiftMonthKey, timeShort } from '$lib/dates';
import type { CalendarView, EventItem, EventCreateInput, EventRecurrence, TaskCreateInput } from '$lib/types';

export function dateText(
	day: string,
	options: Intl.DateTimeFormatOptions = { weekday: 'long', day: 'numeric', month: 'long' }
) {
	return new Date(msFromKey(day)).toLocaleDateString('de-DE', options);
}

export function weekDays(day: string) {
	const start = shiftDayKey(day, -((new Date(msFromKey(day)).getDay() + 6) % 7));
	return Array.from({ length: 7 }, (_, i) => shiftDayKey(start, i));
}

// Beim Blättern vom 31. endet die Auswahl im Zielmonat.
export function moveMonth(day: string, step: number) {
	const next = shiftMonthKey(day.slice(0, 7), step);
	const last = shiftDayKey(`${shiftMonthKey(next, 1)}-01`, -1);
	return `${next}-${String(Math.min(Number(day.slice(-2)), Number(last.slice(-2)))).padStart(2, '0')}`;
}

export function sortEntries(entries: EventItem[]) {
	function rank(item: EventItem) {
		if (item.kind === 'task') return item.overdue ? 0 : item.dueKey ? 3 : 4;
		return item.allDay ? 1 : 2;
	}
	return [...entries].sort((a, b) => rank(a) - rank(b) || (rank(a) === 2 ? a.startMs - b.startMs : 0));
}

export function calendarsFor(calendars: CalendarView[], task: boolean) {
	return calendars.filter(
		(c) =>
			!c.hidden &&
			c.writable &&
			!c.writeDisabled &&
			(!c.supportedComponents.length ||
				c.supportedComponents.some((k) => k.toUpperCase() === (task ? 'VTODO' : 'VEVENT')))
	);
}

export function suggested(calendars: CalendarView[]) {
	const primary = calendars.filter((c) => c.role === 'primary');
	return calendars.find((c) => c.isDefault) ?? (primary.length === 1 ? primary[0] : undefined);
}

export function draft(day: string, time = '', item?: EventItem) {
	const task = item?.kind === 'task';
	const start = task ? item.dueMs : item?.startMs;
	const allDay = !task && !!item?.allDay;
	const first = start != null ? dayKey(start) : task ? (item.dueKey ?? '') : day;
	const clock = start != null ? timeShort(start) : time;
	const end = item
		? item.endMs - (allDay ? 1 : 0)
		: new Date(`${day}T${clock || '09:00'}`).getTime() + 3600000;
	return {
		summary: item?.summary ?? '',
		description: item?.description ?? '',
		location: task ? '' : (item?.location ?? ''),
		category: task ? (item.category ?? '') : '',
		completed: task && !!item.completed,
		day: first,
		time: clock,
		allDay,
		endDay: dayKey(end),
		endTime: timeShort(end),
		recurrence: '' as EventRecurrence | ''
	};
}
export type Draft = ReturnType<typeof draft>;

export function rangeLabel(d: Draft) {
	if (!d.day) return 'Ohne Fälligkeit';
	const extra = d.day === d.endDay ? '' : dayLabel(d.endDay);
	return d.allDay
		? `${dayLabel(d.day) + (extra ? ` – ${extra}` : '')} · ganztägig`
		: `${dayLabel(d.day)}, ${d.time} – ${extra ? `${extra}, ` : ''}${d.endTime}`;
}

function common(d: Draft) {
	if (!d.summary.trim()) throw new Error('Bitte gib einen Titel ein.');
	return { summary: d.summary.trim(), description: d.description };
}

export function taskInput(d: Draft): TaskCreateInput {
	return {
		...common(d),
		category: d.category || null,
		completed: d.completed,
		due: !d.day
			? { kind: 'none' }
			: d.time
				? { kind: 'time', ms: new Date(`${d.day}T${d.time}`).getTime() }
				: { kind: 'date', key: d.day }
	};
}

export function eventInput(
	d: Draft,
	original?: { draft: Draft; startMs: number; endMs: number }
): EventCreateInput {
	const fields = { ...common(d), location: d.location, allDay: d.allDay };
	if (!d.day || !d.endDay || d.day > d.endDay) throw new Error('Bitte prüfe Beginn und Ende.');
	if (d.allDay) return { ...fields, dayKey: d.day, endDateKey: d.endDay };
	const timed = original && !original.draft.allDay;
	const startMs =
		timed && d.day === original.draft.day && d.time === original.draft.time
			? original.startMs
			: new Date(`${d.day}T${d.time}`).getTime();
	const endMs =
		timed && d.endDay === original.draft.endDay && d.endTime === original.draft.endTime
			? original.endMs
			: new Date(`${d.endDay}T${d.endTime}`).getTime();
	if (!(endMs > startMs)) throw new Error('Das Ende muss nach dem Beginn liegen.');
	return { ...fields, startMs, endMs };
}
