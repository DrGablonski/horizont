// Jeder /api-Handler läuft über withUser() — außer den bewusst öffentlichen
// Endpunkten aus PUBLIC_API. Ein neuer Endpunkt ohne withUser fällt hier auf.
import { describe, expect, it } from 'bun:test';
import { isPublicApi, PUBLIC_API } from '$server/lib/publicApi';
import { read, walk } from './files';

const METHODS = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] as const;

/** Nicht öffentlich, aber ohne withUser: der Hook 401t sie, sie brauchen kein locals.user. */
const NO_WRAPPER_NEEDED: Record<string, string> = {
	'POST /api/auth/logout': 'Löscht nur das Cookie; ohne Session antwortet der Hook mit 401.'
};

const routes = walk('src/routes/api', f => f.endsWith('+server.ts')).map(file => {
	const path = `/${file.replace(/^src\/routes\//, '').replace(/\/\+server\.ts$/, '')}`;
	const src = read(file);
	const handlers = METHODS.filter(m => new RegExp(`export const ${m}\\b`).test(src)).map(method => ({
		method,
		wrapped: new RegExp(`export const ${method}\\b[^=]*=\\s*withUser\\b`).test(src)
	}));
	return { file, path, handlers };
});

describe('API-Auth', () => {
	it('findet die Routen', () => {
		expect(routes.length).toBeGreaterThan(10);
	});

	it('nicht-öffentliche Handler laufen über withUser()', () => {
		const unwrapped = routes.flatMap(({ file, path, handlers }) =>
			handlers
				.filter(h => !h.wrapped && !isPublicApi(path, h.method) && !NO_WRAPPER_NEEDED[`${h.method} ${path}`])
				.map(h => `${h.method} ${path} (${file}) — mit withUser() umschließen oder bewusst in PUBLIC_API aufnehmen`)
		);
		expect(unwrapped).toEqual([]);
	});

	it('jeder PUBLIC_API-Eintrag existiert als Handler', () => {
		for (const [path, method] of Object.entries(PUBLIC_API)) {
			const route = routes.find(r => r.path === path);
			expect(route?.handlers.map(h => h.method)).toContain(method);
		}
	});

	it('öffentlich ist nur das exakte Pfad/Methoden-Paar', () => {
		expect(isPublicApi('/api/health', 'GET')).toBe(true);
		expect(isPublicApi('/api/health', 'POST')).toBe(false);
		expect(isPublicApi('/api/feedback', 'GET')).toBe(false);
		expect(isPublicApi('/api/settings/presets', 'GET')).toBe(false);
		expect(isPublicApi('/api/auth/login/', 'POST')).toBe(false);
	});

	it('hooks.server.ts kennt keine eigenen öffentlichen Pfade', () => {
		const hooks = read('src/hooks.server.ts');
		expect(hooks).toContain('isPublicApi(');
		expect(hooks).not.toMatch(/path === '\/api\/(auth|health)/);
	});
});
