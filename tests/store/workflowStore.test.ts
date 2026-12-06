// Tests für verlorene Updates im Workflow-Store: parallele Änderungen und
// fremde Änderungen zwischen Lesen und Schreiben. Der CalDAV-Client wird durch
// einen kleinen In-Memory-Server mit ETags ersetzt.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavSettings, Workflow } from '$lib/types';
import { buildWorkflowIcs } from '$server/caldav/workflowIcs';

class FakeCalDavError extends Error {
	constructor(
		public status: number,
		message: string
	) {
		super(message);
	}
}

const objects = new Map<string, { ics: string; etag: string }>();
let etagCounter = 0;
/** Wird vor dem nächsten PUT einmal ausgeführt (simuliert einen fremden Client). */
let beforeNextPut: (() => void) | null = null;
/** Zählung für die Request-Einsparungs-Tests (S5'/S7). */
const listCalls: string[] = [];
const getObjectCalls: string[] = [];
const collectionCalls: string[] = [];
/** Fehler, den der nächste VTODO-REPORT wirft (404 = Kalender fehlt). */
let todoReportError: Error | null = null;

function store(url: string, ics: string) {
	etagCounter += 1;
	objects.set(url, { ics, etag: `"${etagCounter}"` });
}

const tick = () => new Promise(r => setTimeout(r, 1));

const realClient = await import('$server/caldav/client');

mock.module('$server/caldav/client', () => ({
	...realClient,
	CalDavError: FakeCalDavError,
	resolveHome: async () => ({ home: 'https://dav.test/home/' }),
	collectionExists: async () => {
		collectionCalls.push('exists');
		return true;
	},
	mkCalendar: async () => undefined,
	deleteIcs: async (_s: unknown, url: string) => {
		objects.delete(url);
	},
	// S5': listWorkflows fragt alle Workflows in einem REPORT ab.
	fetchCalendarTodoIcs: async (_s: unknown, url: string) => {
		if (todoReportError) throw todoReportError;
		return [...objects.entries()].filter(([u]) => u.startsWith(url)).map(([, o]) => o.ics);
	},
	listCalendarObjects: async () => {
		listCalls.push('list');
		return [...objects].map(([url, o]) => ({ url, etag: o.etag }));
	},
	getObjectIcs: async (_s: unknown, url: string) => {
		getObjectCalls.push(url);
		return objects.get(url)?.ics ?? null;
	},
	getObjectWithEtag: async (_s: unknown, url: string) => {
		await tick();
		const o = objects.get(url);
		return o ? { ics: o.ics, etag: o.etag } : null;
	},
	putIcs: async (_s: unknown, url: string, ics: string, etag?: string) => {
		await tick();
		if (beforeNextPut) {
			const fn = beforeNextPut;
			beforeNextPut = null;
			fn();
		}
		const current = objects.get(url);
		if (etag && current && current.etag !== etag) {
			throw new FakeCalDavError(409, 'ETag-Mismatch');
		}
		store(url, ics);
		return objects.get(url)?.etag ?? null;
	}
}));

const { updateStep, getWorkflow, listWorkflows } = await import('$server/store/workflowStore');

const settings = {} as CalDavSettings;
const URL_WF = 'https://dav.test/home/workflows/wf1.ics';

function seed(): Workflow {
	const wf: Workflow = {
		id: 'wf1',
		title: 'Morgenroutine',
		notes: '',
		createdAt: 1,
		updatedAt: 1,
		completedAt: null,
		activeStepId: null,
		progress: 0,
		steps: ['a', 'b', 'c'].map(id => ({ id, title: id, done: false, completedAt: null }))
	};
	store(URL_WF, buildWorkflowIcs(wf));
	return wf;
}

beforeEach(() => {
	objects.clear();
	beforeNextPut = null;
	listCalls.length = 0;
	getObjectCalls.length = 0;
	collectionCalls.length = 0;
	todoReportError = null;
});

describe('workflowStore – keine verlorenen Updates', () => {
	it('behält beide Haken, wenn zwei Schritte gleichzeitig abgehakt werden', async () => {
		seed();
		await Promise.all([
			updateStep(settings, 'wf1', 'a', { done: true }),
			updateStep(settings, 'wf1', 'b', { done: true })
		]);
		const wf = await getWorkflow(settings, 'wf1');
		expect(wf?.steps.filter(s => s.done).map(s => s.id)).toEqual(['a', 'b']);
	});

	it('wendet die Änderung erneut an, wenn ein anderer Client dazwischen geschrieben hat', async () => {
		const original = seed();
		beforeNextPut = () => {
			const fremd = structuredClone(original);
			fremd.steps[2].done = true;
			store(URL_WF, buildWorkflowIcs(fremd));
		};
		await updateStep(settings, 'wf1', 'a', { done: true });
		const wf = await getWorkflow(settings, 'wf1');
		expect(wf?.steps.filter(s => s.done).map(s => s.id)).toEqual(['a', 'c']);
	});
});

describe("workflowStore – listWorkflows per REPORT (S5')", () => {
	it('liest alle Workflows in einem REPORT — kein PROPFIND, kein GET je Objekt', async () => {
		seed();
		const wfs = await listWorkflows(settings);
		expect(wfs).toHaveLength(1);
		expect(wfs[0].id).toBe('wf1');
		expect(wfs[0].steps).toHaveLength(3);
		expect(listCalls).toHaveLength(0);
		expect(getObjectCalls).toHaveLength(0);
	});

	it('liefert [] wenn der Workflow-Kalender nicht existiert (404)', async () => {
		todoReportError = new FakeCalDavError(404, 'CalDAV: Aufgaben-Abfrage fehlgeschlagen (HTTP 404).');
		expect(await listWorkflows(settings)).toEqual([]);
	});

	it('lässt andere Fehler (z. B. Auth) durch', async () => {
		todoReportError = new FakeCalDavError(401, 'nein');
		await expect(listWorkflows(settings)).rejects.toBeInstanceOf(FakeCalDavError);
	});
});

describe('workflowStore – mutateWorkflow ohne Existenzprüfung (S7)', () => {
	it('hakt einen Schritt ab, ohne die Existenz des Kalenders zu prüfen (Objekt wurde gelesen)', async () => {
		seed();
		const wf = await updateStep(settings, 'wf1', 'a', { done: true });
		expect(wf?.steps.filter(s => s.done).map(s => s.id)).toEqual(['a']);
		// Das Objekt wurde per GET gelesen ⇒ der Kalender existiert;
		// persist braucht keinen PROPFIND (collectionExists).
		expect(collectionCalls).toHaveLength(0);
	});
});
