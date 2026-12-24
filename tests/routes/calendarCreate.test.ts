// POST /api/calendars: Die zurückgegebene ID muss die sein, die die Discovery
// danach vergibt — egal, ob der Server Collections mit oder ohne Slash nennt.
// Der CalDAV-Client ist ersetzt; die Liste bildet IDs wie listCalendars.
import { describe, expect, it, mock } from 'bun:test';
import { createHash } from 'node:crypto';
import type { CalDavConnection, CalendarView } from '$lib/types';

/** Schreibweise des Servers: Collections mit ('/') oder ohne ('') Slash. */
let slash = '/';
const created: Record<string, string[]> = {};
const idOf = (url: string) => createHash('sha256').update(url).digest('hex').slice(0, 12);

const realClient = await import('$server/caldav/client');
mock.module('$server/caldav/client', () => ({
	...realClient,
	resolveHome: async (conn: CalDavConnection) => ({ home: `${conn.url}/user/` }),
	collectionExists: async () => false,
	mkCalendar: async (conn: CalDavConnection, url: string) => {
		const urls = created[conn.url] ?? [];
		created[conn.url] = [...urls, `${url.replace(/\/$/, '')}${slash}`];
	},
	listCalendars: async (conn: CalDavConnection) =>
		(created[conn.url] ?? []).map(url => ({ id: idOf(url), name: 'Neu', color: '#123456', url }))
}));

const { findCalendarView } = await import('$server/caldav/multi');
const { createConnection, listConnections } = await import('$server/store/connections');
const { GET, POST } = await import('../../src/routes/api/calendars/+server');

describe('POST /api/calendars', () => {
	for (const [label, serverSlash] of [
		['mit', '/'],
		['ohne', '']
	]) {
		it(`liefert ID und Farbe wie die Kalenderliste (Server ${label} Slash)`, async () => {
			slash = serverSlash;
			const user = `create-user-${label}`;
			const conn = createConnection(user, { name: 'Haupt', url: `https://${label}.test`, username: '', password: '' });
			const locals = { user: { id: user } };
			const request = new Request('http://x', {
				method: 'POST',
				body: JSON.stringify({ connectionId: conn.id, name: 'Neu', color: '#abcdef' })
			});

			const res = await POST({ request, locals } as never);
			expect(res.status).toBe(201);
			const view = (await res.json()) as CalendarView;

			const list = await GET({ url: new URL('http://x/api/calendars'), locals } as never);
			const [listed] = ((await list.json()) as { calendars: CalendarView[] }).calendars;
			expect(listed.id).toBe(view.id);
			expect(listed.url).toBe(view.url);
			expect(listed.color).toBe('#abcdef');
			expect(await findCalendarView(user, listConnections(user), view.id)).not.toBeNull();
		});
	}
});
