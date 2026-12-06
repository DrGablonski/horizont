// CalDAV-basierte Persistenz für Workflows.
//
// Jeder Workflow = ein VTODO-Objekt in einem internen "workflows"-Kalender.
// Dateiname == Workflow-Id ({id}.ics), daher ist jeder Zugriff ein direkter GET
// ohne UID-Suche. Der vollständige Zustand liegt als X-HORIZONT (base64-JSON)
// innerhalb des Objekts; siehe caldav/workflowIcs.ts für die Codierung.
//
// Diese Module ist rein: es erhält die CalDAV-Settings als Parameter und hat
// keine Abhängigkeit von store.ts (verhindert Zirkelimporte). store.ts löst
// die Settings auf und delegiert hierher.
//
// Der settings-Parameter stammt ausschließlich aus der primary-Verbindung
// (store.ts/requirePrimary): der interne Workflow-Kalender wird hier nie in
// einer secondary-Verbindung angelegt oder gesucht.

import { randomUUID } from 'node:crypto';
import type {
	CalDavSettings,
	UpdateStepInput,
	UpdateWorkflowInput,
	Workflow,
	WorkflowStep
} from '$lib/types';
import { WORKFLOWS_CALENDAR } from '$server/lib/constants';
import {
	CalDavError,
	collectionExists,
	deleteIcs,
	fetchCalendarTodoIcs,
	getObjectIcs,
	getObjectWithEtag,
	listCalendarObjects,
	mkCalendar,
	putIcs,
	resolveHome
} from '$server/caldav/client';
import { buildWorkflowIcs, parseWorkflowIcs } from '$server/caldav/workflowIcs';

// ── Ableitung der Kalender-URL ────────────────────────────────────────────

/**
 * URL des internen Workflow-Kalenders (ohne Existenzprüfung). Die Settings
 * kommen immer aus der primary-Verbindung, gesucht wird also nur dort.
 */
async function workflowsBase(settings: CalDavSettings): Promise<string> {
	const { home } = await resolveHome(settings);
	return new URL(`${WORKFLOWS_CALENDAR}/`, home).toString();
}

/**
 * Stellt sicher, dass der interne Kalender existiert (legt ihn sonst per
 * MKCALENDAR an) und liefert seine Basis-URL. Nur im Schreibpfad aufrufen;
 * weil nur primary-Settings hereinkommen, entsteht der Kalender nie in einer
 * secondary-Verbindung.
 */
async function ensureWorkflowsCalendar(settings: CalDavSettings): Promise<string> {
	const base = await workflowsBase(settings);
	if (!(await collectionExists(settings, base))) {
		await mkCalendar(settings, base, 'Workflows (intern)', ['VTODO']);
	}
	return base;
}

// ── Abgeleitete Felder (progress, aktiver Schritt, Abschluss) ─────────────

/**
 * Leitet progress/activeStepId/completedAt aus den Steps ab. Rein und
 * idempotent: kein Zeitstempel, damit Lesezugriffe das Objekt nicht
 * mutieren (updatedAt wird ausschließlich beim Schreiben gestempelt).
 */
function derive(wf: Workflow): Workflow {
	let active: WorkflowStep | null = null;
	for (const s of wf.steps) {
		if (!s.done) {
			active = s;
			break;
		}
	}
	const total = wf.steps.length;
	const done = wf.steps.filter((s) => s.done).length;
	const allDone = total > 0 && done === total;

	wf.activeStepId = active ? active.id : null;
	wf.progress = total === 0 ? 0 : done / total;
	if (!allDone) wf.completedAt = null;
	else if (wf.completedAt == null) wf.completedAt = Date.now();
	return wf;
}

// ── Lese-/Schreibpfade ────────────────────────────────────────────────────

/** Liest einen Workflow aus CalDAV (null, wenn nicht vorhanden/ungültig). */
async function readWorkflow(settings: CalDavSettings, id: string): Promise<Workflow | null> {
	const base = await workflowsBase(settings);
	const ics = await getObjectIcs(settings, `${base}${id}.ics`);
	if (ics == null) return null;
	const wf = parseWorkflowIcs(ics);
	if (wf == null) return null;
	return derive(wf);
}

/**
 * Holt den aktuellen ETag eines CalDAV-Objekts (undefined, wenn es noch nicht
 * existiert oder der Server keinen ETag nennt).
 */
async function currentEtag(
	settings: CalDavSettings,
	base: string,
	url: string
): Promise<string | undefined> {
	const objects = await listCalendarObjects(settings, base);
	const obj = objects.find((o) => o.url === url);
	return obj?.etag || undefined;
}

/**
 * Schreibt einen Workflow nach CalDAV. Stempelt updatedAt (die einzige
 * Stelle, wo der Zeitstempel gesetzt wird) und leitet ab. Mit `etag` wird per
 * If-Match geschrieben: hat sich das Objekt seit dem Lesen geändert, wirft
 * putIcs einen CalDavError 409 statt die fremde Änderung zu überschreiben.
 *
 * `base`: Bekannte Basis-URL des Workflow-Kalenders. Wenn der Aufrufer das
 * Objekt gerade erst gelesen hat (mutateWorkflow/deleteWorkflow), existiert
 * der Kalender — die Existenzprüfung (PROPFIND) entfällt dann.
 */
async function persist(
	settings: CalDavSettings,
	wf: Workflow,
	etag?: string,
	base?: string
): Promise<void> {
	wf.updatedAt = Date.now();
	derive(wf);
	const url = `${base ?? (await ensureWorkflowsCalendar(settings))}${wf.id}.ics`;
	await putIcs(settings, url, buildWorkflowIcs(wf), etag);
}

// Pro Workflow läuft immer nur eine Änderung dieses Prozesses gleichzeitig.
// Zwei schnelle Haken hintereinander lesen so nicht denselben alten Stand.
const locks = new Map<string, Promise<unknown>>();

async function withLock<T>(id: string, fn: () => Promise<T>): Promise<T> {
	const previous = locks.get(id) ?? Promise.resolve();
	const run = previous.catch(() => undefined).then(fn);
	const tail = run.catch(() => undefined);
	locks.set(id, tail);
	try {
		return await run;
	} finally {
		if (locks.get(id) === tail) locks.delete(id);
	}
}

const MAX_ATTEMPTS = 3;

/**
 * Liest einen Workflow samt ETag, wendet `change` an und schreibt ihn mit
 * If-Match zurück. Hat ein anderer Client (z. B. eine zweite Server-Instanz
 * oder ein CalDAV-Programm) das Objekt dazwischen geändert, wird neu gelesen
 * und die Änderung erneut angewendet, statt die fremde zu überschreiben.
 */
async function mutateWorkflow(
	settings: CalDavSettings,
	id: string,
	change: (wf: Workflow) => void
): Promise<Workflow | null> {
	return withLock(id, async () => {
		for (let attempt = 1; ; attempt++) {
			const base = await workflowsBase(settings);
			const url = `${base}${id}.ics`;
			const loaded = await getObjectWithEtag(settings, url);
			if (loaded == null) return null;
			const parsed = parseWorkflowIcs(loaded.ics);
			if (parsed == null) return null;
			const wf = derive(parsed);
			const etag = loaded.etag ?? (await currentEtag(settings, base, url));
			change(wf);
			try {
				// Das Objekt wurde soeben gelesen ⇒ der Kalender existiert;
				// persist braucht daher keine Existenzprüfung (spart PROPFIND).
				await persist(settings, wf, etag, base);
				return wf;
			} catch (e) {
				if (e instanceof CalDavError && e.status === 409 && attempt < MAX_ATTEMPTS) continue;
				throw e;
			}
		}
	});
}

// ── Öffentliche API (signiert wie der frühere Datei-Store, nun async) ─────

export async function listWorkflows(settings: CalDavSettings): Promise<Workflow[]> {
	const base = await workflowsBase(settings);
	let icsList: string[];
	try {
		// Ein REPORT für alle Workflows (sie sind VTODOs) statt
		// collectionExists + PROPFIND + N GETs.
		icsList = await fetchCalendarTodoIcs(settings, base);
	} catch (e) {
		// Kalender existiert (noch) nicht → keine Workflows.
		if (e instanceof CalDavError && e.status === 404) return [];
		throw e;
	}

	const out: Workflow[] = [];
	for (const ics of icsList) {
		const wf = parseWorkflowIcs(ics);
		if (wf != null) out.push(derive(wf));
	}
	return out.sort((a, b) => b.updatedAt - a.updatedAt);
}

export async function getWorkflow(settings: CalDavSettings, id: string): Promise<Workflow | null> {
	return readWorkflow(settings, id);
}

export async function createWorkflow(
	settings: CalDavSettings,
	input: { title: string; steps: string[] }
): Promise<Workflow> {
	const now = Date.now();
	const title = (input.title ?? '').trim() || 'Neuer Workflow';
	const steps: WorkflowStep[] = (input.steps ?? [])
		.map((s) => (s ?? '').trim())
		.filter((s) => s.length > 0)
		.map((s) => ({ id: randomUUID(), title: s, done: false, completedAt: null }));

	const wf: Workflow = {
		id: randomUUID(),
		title,
		notes: '',
		createdAt: now,
		updatedAt: now,
		completedAt: null,
		activeStepId: null,
		steps,
		progress: 0
	};
	await persist(settings, wf);
	return wf;
}

export async function updateWorkflow(
	settings: CalDavSettings,
	id: string,
	patch: UpdateWorkflowInput
): Promise<Workflow | null> {
	return mutateWorkflow(settings, id, (wf) => {
		if (typeof patch.title === 'string' && patch.title.trim()) wf.title = patch.title.trim();
		if (typeof patch.notes === 'string') wf.notes = patch.notes;
	});
}

export async function deleteWorkflow(settings: CalDavSettings, id: string): Promise<boolean> {
	const wf = await readWorkflow(settings, id);
	if (wf == null) return false;
	// Das Objekt wurde soeben gelesen ⇒ der Kalender existiert; die
	// Existenzprüfung (PROPFIND) entfällt.
	const base = await workflowsBase(settings);
	await deleteIcs(settings, `${base}${id}.ics`);
	return true;
}

export async function addStep(settings: CalDavSettings, id: string, title: string): Promise<Workflow | null> {
	const t = (title ?? '').trim();
	return mutateWorkflow(settings, id, (wf) => {
		if (t) wf.steps.push({ id: randomUUID(), title: t, done: false, completedAt: null });
	});
}

export async function updateStep(
	settings: CalDavSettings,
	id: string,
	stepId: string,
	patch: UpdateStepInput
): Promise<Workflow | null> {
	return mutateWorkflow(settings, id, (wf) => {
		const step = wf.steps.find((s) => s.id === stepId);
		if (!step) return;
		if (typeof patch.title === 'string' && patch.title.trim()) step.title = patch.title.trim();
		if (typeof patch.done === 'boolean' && patch.done !== step.done) {
			step.done = patch.done;
			step.completedAt = patch.done ? Date.now() : null;
		}
	});
}

export async function deleteStep(
	settings: CalDavSettings,
	id: string,
	stepId: string
): Promise<Workflow | null> {
	return mutateWorkflow(settings, id, (wf) => {
		wf.steps = wf.steps.filter((s) => s.id !== stepId);
	});
}

export async function resetWorkflow(settings: CalDavSettings, id: string): Promise<Workflow | null> {
	return mutateWorkflow(settings, id, (wf) => {
		for (const s of wf.steps) {
			s.done = false;
			s.completedAt = null;
		}
		wf.completedAt = null;
	});
}
