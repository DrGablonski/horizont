// Einheitliche Fehlerabbildung aller /api-Routen: Status-Codes und { error }-Form.
import { describe, expect, it } from 'bun:test';
import { CalDavAuthError, CalDavError } from '$server/caldav/client';
import { RecurringEventError } from '$server/caldav/icswriter';
import { mapError, withUser } from '$server/lib/route';
import { NotConfiguredError } from '$server/lib/workflowErrors';
import { NotFoundError, ReadOnlyError, ValidationError } from '$server/lib/write';

async function mapped(e: unknown) {
	const res = mapError(e);
	return [res.status, ((await res.json()) as { error: string }).error];
}

describe('mapError', () => {
	it.each([
		[new ValidationError('kaputt'), 400],
		[new NotFoundError('weg'), 404],
		[new ReadOnlyError(), 403],
		[new NotConfiguredError('Keine Hauptverbindung.'), 503],
		[new RecurringEventError(), 409],
		[new Error('sonstwas'), 400]
	])('%p → %i', async (err, status) => {
		const [s, msg] = await mapped(err);
		expect(s).toBe(status);
		expect(msg).toBe((err as Error).message);
	});

	it('CalDAV: 4xx des Servers durchreichen, alles andere 502; falsches CalDAV-Passwort nie 401', async () => {
		expect((await mapped(new CalDavError(409, 'Konflikt')))[0]).toBe(409);
		expect((await mapped(new CalDavError(500, 'down')))[0]).toBe(502);
		expect((await mapped(new CalDavAuthError(401)))[0]).toBe(502);
	});

	it('Unbekanntes → 500', async () => {
		expect(await mapped('string')).toEqual([500, 'Unbekannter Fehler']);
	});
});

describe('withUser', () => {
	it('ohne User 401, Fehler im Handler über mapError', async () => {
		const handler = withUser(() => {
			throw new ReadOnlyError();
		});
		const anon = await handler({ locals: {} } as never);
		expect(anon.status).toBe(401);
		const authed = await handler({ locals: { user: { id: 'u' } } } as never);
		expect(authed.status).toBe(403);
	});
});
