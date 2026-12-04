// DELETE /api/calendars/[id]: Löschbestätigung per exaktem Namen und die
// beiden geschützten Fälle (interner Workflow-Kalender, letzter beschreibbarer
// Kalender der Hauptverbindung). Der CalDAV-Client ist durch Fixtures ersetzt.
import { beforeEach, describe, expect, it, mock } from 'bun:test';
import type { CalDavCalendar, CalDavConnection } from '$lib/types';

const calendarsByServer: Record<string, CalDavCalendar[]> = {};
const deleted: string[] = [];

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async (conn: CalDavConnection) => ({ home: `${conn.url}/` }),
	listCalendars: async (conn: CalDavConnection) => calendarsByServer[conn.url] ?? [],
	deleteCollection: async (_s: unknown, url: string) => {
		deleted.push(url);
	}
}));

const { createConnection } = await import('$server/store/connections');
const { DELETE } = await import('../../src/routes/api/calendars/[id]/+server');

let n = 0;
let user = '';

function cal(id: string, server: string, path = id): CalDavCalendar {
	return { id, name: `Kalender ${id}`, color: '#123456', url: `${server}/${path}/` };
}

async function del(id: string, name: string) {
	const request = new Request('http://x', { method: 'DELETE', body: JSON.stringify({ name }) });
	const res = await DELETE({ params: { id }, request, locals: { user: { id: user } } } as never);
	return { status: res.status, body: (await res.json()) as { error?: string; ok?: boolean } };
}

beforeEach(() => {
	n += 1;
	user = `del-user-${n}`;
	deleted.length = 0;
	const main = createConnection(user, { name: 'Haupt', url: `https://haupt-${n}.test`, username: '', password: '' });
	const extra = createConnection(user, { name: 'Zusatz', url: `https://zusatz-${n}.test`, username: '', password: '' });
	calendarsByServer[main.url] = [cal('privat', main.url), cal('intern', main.url, 'workflows')];
	calendarsByServer[extra.url] = [cal('familie', extra.url)];
});

describe('DELETE /api/calendars/[id]', () => {
	it('verlangt den exakten Namen als Bestätigung', async () => {
		expect((await del('familie', 'kalender familie')).status).toBe(403);
		expect(deleted).toEqual([]);
		const ok = await del('familie', 'Kalender familie');
		expect(ok).toEqual({ status: 200, body: { ok: true } });
		expect(deleted).toEqual([`https://zusatz-${n}.test/familie/`]);
	});

	it('schützt den internen Workflow-Kalender', async () => {
		expect((await del('intern', 'Kalender intern')).status).toBe(403);
		expect(deleted).toEqual([]);
	});

	it('schützt den letzten beschreibbaren Kalender der Hauptverbindung', async () => {
		// „intern“ zählt mit als beschreibbar – erst ohne ihn ist „privat“ der letzte.
		calendarsByServer[`https://haupt-${n}.test`] = [cal('privat', `https://haupt-${n}.test`)];
		const res = await del('privat', 'Kalender privat');
		expect(res.status).toBe(403);
		expect(res.body.error).toContain('letzte beschreibbare');
		expect(deleted).toEqual([]);
	});

	it('unbekannter Kalender → 404', async () => {
		expect((await del('gibts-nicht', 'x')).status).toBe(404);
	});
});
