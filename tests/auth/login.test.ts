// POST /api/auth/login: Die Meldung nennt, was an der Anmeldung nicht stimmt.
import { describe, expect, it, mock } from 'bun:test';

const users: string[] = [];
const realStore = await import('$server/auth/userStore');
mock.module('$server/auth/userStore', () => ({
	...realStore,
	hasUsers: () => users.length > 0,
	getUserByUsername: (name: string) => (users.includes(name) ? { id: 'u1', username: name } : null),
	verifyPassword: (_user: unknown, password: string) => password === 'richtig',
	touchLastLogin: () => {}
}));
const { POST } = await import('../../src/routes/api/auth/login/+server');

async function login(username: string, password: string) {
	const url = new URL('http://localhost/api/auth/login');
	const request = new Request(url, { method: 'POST', body: JSON.stringify({ username, password }) });
	const res = await POST({ request, url, cookies: { set: () => {} } } as never);
	return { status: res.status, error: ((await res.json()) as { error?: string }).error };
}

describe('Anmeldung', () => {
	it('meldet fehlendes Konto, unbekannten Benutzer und falsches Passwort getrennt', async () => {
		expect(await login('alex', 'richtig')).toEqual({
			status: 401,
			error: 'Auf diesem Server ist noch kein Konto eingerichtet.'
		});
		users.push('alex');
		expect(await login('axel', 'richtig')).toEqual({
			status: 401,
			error: 'Den Benutzer „axel“ gibt es nicht.'
		});
		expect(await login('alex', 'falsch')).toEqual({ status: 401, error: 'Das Passwort ist falsch.' });
		expect((await login('alex', 'richtig')).status).toBe(200);
	});
});
