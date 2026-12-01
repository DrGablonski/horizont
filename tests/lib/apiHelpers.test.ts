// Tests für Rate-Limiter und streamend begrenztes Body-Lesen (Feedback-Endpunkt).
import { describe, expect, it } from 'bun:test';
import { BodyTooLargeError, createRateLimiter, readBodyBytes } from '$server/auth/apiHelpers';

function chunkedRequest(chunks: number[]): Request {
	const stream = new ReadableStream<Uint8Array>({
		start(controller) {
			for (const size of chunks) controller.enqueue(new Uint8Array(size));
			controller.close();
		}
	});
	// Ohne Content-Length, wie ein chunked Upload.
	return new Request('http://localhost/api/feedback', {
		method: 'POST',
		body: stream,
		// @ts-expect-error duplex ist für Streaming-Bodies nötig, fehlt aber in den DOM-Typen
		duplex: 'half'
	});
}

describe('createRateLimiter', () => {
	it('lässt bis zum Maximum durch und sperrt danach', () => {
		const limited = createRateLimiter(60_000, 3);
		expect([limited('a'), limited('a'), limited('a')]).toEqual([false, false, false]);
		expect(limited('a')).toBe(true);
	});

	it('zählt Schlüssel getrennt', () => {
		const limited = createRateLimiter(60_000, 1);
		expect(limited('a')).toBe(false);
		expect(limited('b')).toBe(false);
		expect(limited('a')).toBe(true);
	});
});

describe('readBodyBytes', () => {
	it('liest einen Body unter dem Limit vollständig', async () => {
		const bytes = await readBodyBytes(chunkedRequest([100, 200]), 1000);
		expect(bytes.byteLength).toBe(300);
	});

	it('bricht ohne Content-Length über dem Limit ab', async () => {
		await expect(readBodyBytes(chunkedRequest([600, 600]), 1000)).rejects.toBeInstanceOf(BodyTooLargeError);
	});
});
