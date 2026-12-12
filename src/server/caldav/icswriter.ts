// Baut und aktualisiert ICS-Blöcke (VEVENT / VTODO) über ical.js.
// Zeitpunkte werden in UTC (mit Z) geschrieben: das ist eindeutig, braucht
// keine VTIMEZONE und wird von jedem CalDAV-Client richtig angezeigt, egal in
// welcher Zeitzone das Gerät gerade ist. Ganztägige Werte bleiben VALUE=DATE.

import Ical from 'ical.js';
import { dayKey } from '$lib/dates';
import type { EventRecurrence } from '$lib/types';

// ── Fold / Unfold (RFC 5545 §3.1) ─────────────────────────────────────────

/** Faltet umgebruchszeilen zurück zu kompletten Zeilen. */
export function unfold(ics: string): string {
	return ics.replace(/\r\n[ \t]/g, '').replace(/\n[ \t]/g, '');
}

function foldLine(line: string): string {
	const buf = Buffer.from(line, 'utf8');
	if (buf.length <= 75) return line;

	const out: string[] = [];
	let remaining = line;
	let first = true;

	while (remaining.length > 0) {
		const maxBytes = first ? 75 : 74;
		let cut = 0;
		let bytes = 0;
		for (const ch of remaining) {
			const chBytes = Buffer.byteLength(ch, 'utf8');
			if (bytes + chBytes > maxBytes) break;
			bytes += chBytes;
			cut += ch.length;
		}
		if (cut === 0) cut = 1;
		const segment = remaining.slice(0, cut);
		remaining = remaining.slice(cut);
		out.push(first ? segment : ' ' + segment);
		first = false;
	}

	return out.join('\r\n');
}

/** Faltet einen ICS-Text an 75 Oktet (RFC-konform, byte-aware). */
export function foldIcs(raw: string): string {
	return raw
		.split('\r\n')
		.map(foldLine)
		.join('\r\n');
}

/** Serialisiert einen ical.js Component zu RFC-konformem ICS-Text. */
export function serialize(comp: any): string {
	const raw = comp.toString();
	return foldIcs(unfold(raw));
}

// ── Zeit-Helfer ───────────────────────────────────────────────────────────

/** Epoch ms → ical.js UTC-Time (wird mit Z serialisiert). */
export function timeFromMs(ms: number): any {
	return Ical.Time.fromJSDate(new Date(ms), true);
}

/** Aktueller Zeitpunkt in UTC (für COMPLETED, das laut RFC UTC sein muss). */
function nowUtc(): any {
	return Ical.Time.fromJSDate(new Date(), true);
}

/** YYYY-MM-DD → ical.js all-day Date (isDate=true, VALUE=DATE). */
export function dateFromKey(key: string): any {
	const [y, m, d] = key.split('-').map(Number);
	return new (Ical.Time as any)({ year: y, month: m, day: d });
}

/** YYYY-MM-DD → nächster Tag (für exclusive DTEND). */
export function addOneDayToKey(key: string): string {
	const [y, m, d] = key.split('-').map(Number);
	const dt = new Date(y, m - 1, d + 1);
	const yy = dt.getFullYear();
	const mm = String(dt.getMonth() + 1).padStart(2, '0');
	const dd = String(dt.getDate()).padStart(2, '0');
	return `${yy}-${mm}-${dd}`;
}

// ── Skeleton-Generatoren ──────────────────────────────────────────────────

function makeVCalendar(): any {
	const j = Ical.parse('BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Horizont//EN\r\nEND:VCALENDAR') as any;
	return new Ical.Component(j);
}

function makeVEVENT(): any {
	const j = Ical.parse('BEGIN:VEVENT\r\nEND:VEVENT') as any;
	return new Ical.Component(j);
}

function makeVTODO(): any {
	const j = Ical.parse('BEGIN:VTODO\r\nEND:VTODO') as any;
	return new Ical.Component(j);
}

// ── Property-Helfer ───────────────────────────────────────────────────────

/**
 * Setzt eine Datums-Property neu. Die alte Property wird komplett ersetzt,
 * damit keine Parameter wie TZID oder VALUE=DATE vom alten Wert übrig
 * bleiben (sonst würde z. B. eine UTC-Zeit als New-York-Zeit gelesen).
 */
function setDateProperty(comp: any, name: string, value: any): void {
	comp.removeAllProperties(name);
	comp.addPropertyWithValue(name, value);
}

/** Markiert eine Aufgabe RFC-konform als erledigt bzw. offen. */
function setTaskCompleted(comp: any, completed: boolean): void {
	if (completed) {
		setDateProperty(comp, 'completed', nowUtc());
		comp.updatePropertyWithValue('status', 'COMPLETED');
		comp.updatePropertyWithValue('percent-complete', 100);
	} else {
		comp.removeAllProperties('completed');
		comp.removeAllProperties('percent-complete');
		comp.updatePropertyWithValue('status', 'NEEDS-ACTION');
	}
}

function setOptionalText(comp: any, name: string, value: string | undefined): void {
	if (value != null && value.trim().length > 0) {
		comp.updatePropertyWithValue(name, value);
	} else if (comp.hasProperty(name)) {
		comp.removeProperty(name);
	}
}

// ── Event-Felder anwenden ─────────────────────────────────────────────────

interface EventFields {
	summary: string;
	location?: string;
	description?: string;
	allDay: boolean;
	dayKey?: string;
	endDateKey?: string;
	startMs?: number;
	endMs?: number;
	/** Nur beim Anlegen: Wiederholungs-Intervall der Serie (RRULE:FREQ). */
	recurrence?: EventRecurrence;
	/** Nur beim Ändern einer Serie: Beginn des Vorkommens (Epoch ms). */
	occurrenceMs?: number;
}

/**
 * Schreibt die Felder in ein VEVENT. `location` und `description` werden nur
 * angefasst, wenn sie im Input vorkommen: `undefined` lässt den alten Wert
 * stehen, ein leerer String entfernt ihn. Clients, die das Feld gar nicht
 * kennen, löschen so keine Notizen mehr.
 */
function applyEventFields(comp: any, input: EventFields): void {
	comp.updatePropertyWithValue('summary', input.summary);
	if (input.location !== undefined) setOptionalText(comp, 'location', input.location);
	if (input.description !== undefined) setOptionalText(comp, 'description', input.description);

	// DTEND wird immer explizit geschrieben; DURATION daneben wäre RFC-widrig.
	comp.removeAllProperties('duration');

	if (input.allDay) {
		if (input.dayKey) {
			setDateProperty(comp, 'dtstart', dateFromKey(input.dayKey));
		}
		const endKey = input.endDateKey || input.dayKey;
		if (endKey) {
			setDateProperty(comp, 'dtend', dateFromKey(addOneDayToKey(endKey)));
		}
	} else {
		if (input.startMs != null) {
			setDateProperty(comp, 'dtstart', timeFromMs(input.startMs));
		}
		if (input.endMs != null) {
			setDateProperty(comp, 'dtend', timeFromMs(input.endMs));
		}
	}
}

/** Tage zwischen zwei YYYY-MM-DD-Werten (b - a). */
function daysBetween(a: { year: number; month: number; day: number }, b: { year: number; month: number; day: number }): number {
	const ua = Date.UTC(a.year, a.month - 1, a.day);
	const ub = Date.UTC(b.year, b.month - 1, b.day);
	return Math.round((ub - ua) / 86_400_000);
}

function keyPlusDays(key: string, days: number): string {
	const [y, m, d] = key.split('-').map(Number);
	const dt = new Date(Date.UTC(y, m - 1, d + days));
	return dt.toISOString().slice(0, 10);
}

/**
 * Ergänzt fehlende Endwerte aus dem bestehenden Termin, damit ein Update die
 * Dauer behält: ein mehrtägiger Ganztagstermin bleibt mehrtägig, ein Termin
 * mit Uhrzeit behält seine Länge (Standard 1 h, wenn nichts bekannt ist).
 */
function withPreservedEnd(vevent: any, input: EventFields): EventFields {
	let start: any = null;
	let end: any = null;
	try {
		const ev = new Ical.Event(vevent);
		start = ev.startDate;
		end = ev.endDate;
	} catch {
		/* kaputter Altbestand: dann gelten die Standardwerte */
	}

	if (input.allDay) {
		if (input.endDateKey || !input.dayKey) return input;
		if (start?.isDate && end?.isDate) {
			const span = daysBetween(start, end); // DTEND ist exklusiv
			if (span > 1) return { ...input, endDateKey: keyPlusDays(input.dayKey, span - 1) };
		}
		return input;
	}

	if (input.endMs != null || input.startMs == null) return input;
	let durationMs = 3_600_000;
	if (start && end && !start.isDate && !end.isDate) {
		const d = end.toJSDate().getTime() - start.toJSDate().getTime();
		if (d > 0) durationMs = d;
	}
	return { ...input, endMs: input.startMs + durationMs };
}

/** Fehler: der Termin gehört zu einer Serie, die Horizont nicht sicher ändern kann. */
export class RecurringEventError extends Error {
	constructor(message?: string) {
		super(
			message ??
				'Wiederholungstermin: für die Änderung occurrenceMs (Beginn des gewünschten Vorkommens, z. B. aus den events) mitsenden — oder die Serie im Kalender-Programm bearbeiten.'
		);
		this.name = 'RecurringEventError';
	}
}

/**
 * True, wenn die Ressource eine Serie enthält (RRULE/RDATE oder einzeln
 * verschobene Vorkommen per RECURRENCE-ID). Solche Termine würde ein
 * einfaches Update bzw. Löschen als Ganzes treffen.
 */
export function isRecurringIcs(ics: string, uid: string): boolean {
	let vcal: any;
	try {
		vcal = new Ical.Component(Ical.parse(unfold(ics)) as any);
	} catch {
		return false;
	}
	const vevents: any[] = vcal.getAllSubcomponents('vevent') ?? [];
	return vevents.some(
		(v) =>
			v.getFirstPropertyValue?.('uid') === uid &&
			(v.hasProperty('rrule') || v.hasProperty('rdate') || v.hasProperty('recurrence-id'))
	);
}

// ── Serien-Helfer (RRULE, Vorkommen, RECURRENCE-ID) ───────────────────────

/** Setzt RRULE:FREQ=<Intervall>. (ical.js serialisiert einen rohen String als `recur`-Wert nicht sauber.) */
function setRrule(comp: any, freq: EventRecurrence): void {
	comp.removeAllProperties('rrule');
	comp.addProperty(Ical.Property.fromString(`RRULE:FREQ=${freq.toUpperCase()}`));
}

/** strukturelles Minimum eines ical.js Time-Objekts (siehe ical.ts). */
interface IcalTimeLike {
	isDate: boolean;
	year: number;
	month: number; // 1–12
	day: number;
	toJSDate(): Date;
}

/** ical.js Time → Epoch ms (alltag: lokale Mitternacht, sonst absolute Zeit). */
function timeToMs(t: IcalTimeLike): number {
	if (t.isDate) return new Date(t.year, t.month - 1, t.day).getTime();
	return t.toJSDate().getTime();
}

/** DTSTART eines VEVENT als ical.js Time (null bei unparsebarem Altbestand). */
function startOf(vevent: any): IcalTimeLike | null {
	try {
		return new Ical.Event(vevent).startDate as IcalTimeLike | null;
	} catch {
		return null;
	}
}

/** RECURRENCE-ID-Wert für einen Vorkommens-Beginn (alltag: VALUE=DATE, sonst UTC). */
function recurrenceIdValue(startMs: number, isDate: boolean): any {
	return isDate ? dateFromKey(dayKey(startMs)) : timeFromMs(startMs);
}

/** Ergebnis der Serien-Zielwahl: das zu ändernde VEVENT + Dauer-Quelle. */
interface SeriesTarget {
	target: any;
	/** Von der Dauer/Bearbeitung werden soll (bei frischer Ausnahme: die Serie). */
	preserveFrom: any;
}

/**
 * Ziel-VEVENT für die Änderung eines Serientermins. Ohne occurrenceMs wird
 * die Änderung abgelehnt (RecurringEventError — sie wäre mehrdeutig). Mit
 * occurrenceMs wird stets das genannte Vorkommen als Ausnahme (RECURRENCE-ID)
 * geschrieben — auch wenn es der Serienbeginn ist: die Serie selbst bleibt
 * unverändert verankert. Eine bereits vorhandene Ausnahme für dieses
 * Vorkommen wird aktualisiert statt dupliziert.
 */
function seriesTarget(
	vevents: any[],
	vcal: any,
	firstMatch: any,
	uid: string,
	input: EventFields
): SeriesTarget {
	if (input.occurrenceMs == null || !Number.isFinite(input.occurrenceMs)) {
		throw new RecurringEventError();
	}

	const isUid = (v: any) => v.getFirstPropertyValue?.('uid') === uid;
	const master = vevents.find((v) => isUid(v) && !v.hasProperty('recurrence-id'));
	if (!master) return { target: firstMatch, preserveFrom: firstMatch }; // verwaiste Ausnahme

	// Vorhandene Ausnahme für genau dieses Vorkommen?
	const existing = vevents.find(
		(v) =>
			isUid(v) &&
			v.hasProperty('recurrence-id') &&
			timeToMs(v.getFirstPropertyValue('recurrence-id') as IcalTimeLike) === input.occurrenceMs
	);
	if (existing) return { target: existing, preserveFrom: existing };

	const masterStart = startOf(master);
	const exc = makeVEVENT();
	exc.updatePropertyWithValue('uid', uid);
	exc.updatePropertyWithValue(
		'recurrence-id',
		recurrenceIdValue(input.occurrenceMs, Boolean(masterStart?.isDate))
	);
	vcal.addSubcomponent(exc);
	// Frische Ausnahme hat noch keine Termine: Dauer von der Serie übernehmen.
	return { target: exc, preserveFrom: master };
}

// ── Event: neu erstellen ──────────────────────────────────────────────────

export function buildEventIcs(uid: string, input: EventFields): { uid: string; ics: string } {
	const vcal = makeVCalendar();
	const vevent = makeVEVENT();
	vevent.updatePropertyWithValue('uid', uid);
	applyEventFields(vevent, input);
	if (input.recurrence) setRrule(vevent, input.recurrence);
	vcal.addSubcomponent(vevent);
	return { uid, ics: serialize(vcal) };
}

// ── Event: bestehendes aktualisieren ──────────────────────────────────────

/**
 * Aktualisiert ein VEVENT. `fields` sind die tatsächlich geschriebenen Werte
 * (inklusive übernommener Dauer, Ort und Beschreibung) für die API-Antwort.
 */
export function updateEventIcs(
	existingIcs: string,
	uid: string,
	input: EventFields
): { uid: string; ics: string; fields: EventFields } {
	const j = Ical.parse(unfold(existingIcs)) as any;
	const vcal = new Ical.Component(j);

	const vevents: any[] = vcal.getAllSubcomponents('vevent') ?? [];
	let vevent: any = null;
	for (const v of vevents) {
		if (v.getFirstPropertyValue?.('uid') === uid) {
			vevent = v;
			break;
		}
	}

	// Dauer-Quelle für die Feldübernahme (bei einer frischen Ausnahme: die Serie).
	let durationSource: any = null;

	if (!vevent) {
		vevent = makeVEVENT();
		vevent.updatePropertyWithValue('uid', uid);
		vcal.addSubcomponent(vevent);
	} else if (isRecurringIcs(existingIcs, uid)) {
		// Serie: ohne occurrenceMs mehrdeutig (409), mit occurrenceMs wird
		// genau dieses Vorkommen als Ausnahme (RECURRENCE-ID) geschrieben.
		const target = seriesTarget(vevents, vcal, vevent, uid, input);
		vevent = target.target;
		durationSource = target.preserveFrom;
	}

	const fields = withPreservedEnd(durationSource ?? vevent, input);
	applyEventFields(vevent, fields);
	const text = (name: string): string | undefined => {
		const v = vevent.getFirstPropertyValue(name);
		return v == null || String(v).trim() === '' ? undefined : String(v);
	};
	return {
		uid,
		ics: serialize(vcal),
		fields: { ...fields, location: text('location'), description: text('description') }
	};
}

// ── Task-Felder anwenden (voll, für Create) ──────────────────────────────

interface TaskFields {
	summary: string;
	description?: string;
	completed?: boolean;
	due?: { kind: 'none' } | { kind: 'date'; key: string } | { kind: 'time'; ms: number };
	category?: string | null;
}

function applyTaskFields(comp: any, input: TaskFields): void {
	comp.updatePropertyWithValue('summary', input.summary);
	setOptionalText(comp, 'description', input.description);

	setTaskCompleted(comp, Boolean(input.completed));

	if (input.due != null) {
		if (input.due.kind === 'none') {
			if (comp.hasProperty('due')) comp.removeProperty('due');
		} else if (input.due.kind === 'date') {
			setDateProperty(comp, 'due', dateFromKey(input.due.key));
		} else if (input.due.kind === 'time') {
			setDateProperty(comp, 'due', timeFromMs(input.due.ms));
		}
	}

	if (input.category != null) {
		comp.updatePropertyWithValue('categories', input.category);
	} else if (comp.hasProperty('categories')) {
		comp.removeProperty('categories');
	}
}

// ── Task: neu erstellen ───────────────────────────────────────────────────

export function buildTaskIcs(uid: string, input: TaskFields): { uid: string; ics: string } {
	const vcal = makeVCalendar();
	const vtodo = makeVTODO();
	vtodo.updatePropertyWithValue('uid', uid);
	applyTaskFields(vtodo, input);
	vcal.addSubcomponent(vtodo);
	return { uid, ics: serialize(vcal) };
}

// ── Task: bestehendes aktualisieren (partial) ─────────────────────────────

interface TaskPatch {
	summary?: string;
	description?: string;
	completed?: boolean;
	due?: { kind: 'none' } | { kind: 'date'; key: string } | { kind: 'time'; ms: number };
	category?: string | null;
}

export function updateTaskIcs(existingIcs: string, uid: string, patch: TaskPatch): { uid: string; ics: string } {
	const j = Ical.parse(unfold(existingIcs)) as any;
	const vcal = new Ical.Component(j);

	const vtodos: any[] = vcal.getAllSubcomponents('vtodo') ?? [];
	let vtodo: any = null;
	for (const v of vtodos) {
		if (v.getFirstPropertyValue?.('uid') === uid) {
			vtodo = v;
			break;
		}
	}

	if (!vtodo) {
		vtodo = makeVTODO();
		vtodo.updatePropertyWithValue('uid', uid);
		vcal.addSubcomponent(vtodo);
	}

	if (patch.summary != null) vtodo.updatePropertyWithValue('summary', patch.summary);
	if (patch.description !== undefined) setOptionalText(vtodo, 'description', patch.description);

	if (patch.completed != null) setTaskCompleted(vtodo, patch.completed);

	if (patch.due != null) {
		if (patch.due.kind === 'none') {
			if (vtodo.hasProperty('due')) vtodo.removeProperty('due');
		} else if (patch.due.kind === 'date') {
			setDateProperty(vtodo, 'due', dateFromKey(patch.due.key));
		} else if (patch.due.kind === 'time') {
			setDateProperty(vtodo, 'due', timeFromMs(patch.due.ms));
		}
	}

	if (patch.category !== undefined) {
		if (patch.category == null) {
			if (vtodo.hasProperty('categories')) vtodo.removeProperty('categories');
		} else {
			vtodo.updatePropertyWithValue('categories', patch.category);
		}
		// Kategorie explizit gesetzt/entfernt → alte PRIORITY entfernen,
		// damit sie nicht als Fallback-Kategorie mitredet.
		if (vtodo.hasProperty('priority')) vtodo.removeProperty('priority');
	}

	return { uid, ics: serialize(vcal) };
}
