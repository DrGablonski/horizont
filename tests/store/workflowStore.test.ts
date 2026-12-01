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
	collectionExists: async () => true,
	mkCalendar: async () => undefined,
	deleteIcs: async (_s: unknown, url: string) => {
		objects.delete(url);
	},
	listCalendarObjects: async () => [...objects].map(([url, o]) => ({ url, etag: o.etag })),
	getObjectIcs: async (_s: unknown, url: string) => objects.get(url)?.ics ?? null,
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

const { updateStep, getWorkflow } = await import('$server/store/workflowStore');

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
