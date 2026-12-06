// Tests für die Bearer-Token-Verifikation (S2): der Verifikations-Cache
// macht wiederholte Auflösungen billig (kein scrypt), Widerruf,
// Regenerate und das Verschwinden der Token-Datei wirken sofort.
import { describe, expect, it } from 'bun:test';
import { rmSync } from 'node:fs';
import { join } from 'node:path';
import { generateApiToken, resolveApiTokenUser, revokeApiToken } from '$server/auth/apiToken';
import { createUser } from '$server/auth/userStore';
import { DATA_DIR } from '$server/lib/constants';

const user = createUser({ username: 'token-user', password: 'geheim123' });

describe('resolveApiTokenUser', () => {
	it('löst einen gültigen Token auf; der zweite Aufruf nutzt den Cache (ohne scrypt)', async () => {
		const { token } = generateApiToken(user.id);
		const first = await resolveApiTokenUser(token);
		expect(first?.username).toBe('token-user');

		const t0 = performance.now();
		const second = await resolveApiTokenUser(token);
		const ms = performance.now() - t0;
		expect(second?.id).toBe(user.id);
		// Cache-Treffer: Dateilesen statt eines scrypt-Durchlaufs (~38 ms).
		expect(ms).toBeLessThan(20);
	});

	it('wirkt sofort nach dem Widerruf', async () => {
		const { token } = generateApiToken(user.id);
		await resolveApiTokenUser(token); // einmal cachen
		revokeApiToken(user.id);
		expect(await resolveApiTokenUser(token)).toBeNull();
	});

	it('lehnt einen alten Token nach neuer Generierung ab', async () => {
		const { token: alt } = generateApiToken(user.id);
		await resolveApiTokenUser(alt);
		const { token: neu } = generateApiToken(user.id);
		expect(await resolveApiTokenUser(alt)).toBeNull();
		expect((await resolveApiTokenUser(neu))?.id).toBe(user.id);
	});

	it('verwirft den Cache-Eintrag, wenn die Token-Datei verschwindet', async () => {
		const { token } = generateApiToken(user.id);
		await resolveApiTokenUser(token);
		rmSync(join(DATA_DIR, 'users', user.id, 'api-token.json'));
		expect(await resolveApiTokenUser(token)).toBeNull();
	});
});
