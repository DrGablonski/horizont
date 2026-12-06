// POST /api/feedback — „Fehler melden" aus den Apps (multipart/form-data).
//
// Öffentlicher Endpunkt (siehe hooks.server.ts): der Feedback-Button soll auch
// am Login-Screen funktionieren, wenn eine Session fehlt. Weil der Server aus
// dem Internet erreichbar ist, gelten Grenzen:
//   - angemeldet:   20 Meldungen pro Stunde und Benutzer, Screenshot bis 12 MiB
//   - anonym:        3 Meldungen pro Stunde und IP, 10 pro Stunde insgesamt,
//                    Screenshot bis 4 MiB
// Der Body wird streamend begrenzt (auch ohne Content-Length). Fehlertexte von
// Forgejo gehen nur ins Server-Log, nie an den Client.
//
// Body: JSON (Apps) oder multipart/form-data (Web), Felder:
//   description  Pflichttext, was kaputt ist (die erste Zeile wird der Titel)
//   context      optionales JSON: App-Version, iOS, Gerät, Server-URL, Zeit
//   screenshot   optionales JPEG/PNG (JSON: base64-String)
//
// Das Issue entsteht im konfigurierten Forgejo-Repo mit Label „bug"; ein
// Screenshot wird als Anhang hochgeladen. Antwort: { ok, url, index }.

import { json } from '@sveltejs/kit';
import { createIssue, forgejoConfigured, uploadAttachment } from '$server/lib/forgejo';
import {
	BodyTooLargeError,
	clientIp,
	createRateLimiter,
	readBodyBytes
} from '$server/auth/apiHelpers';

const HOUR_MS = 60 * 60 * 1000;
const MAX_BODY_USER = 12 * 1024 * 1024;
const MAX_BODY_ANON = 4 * 1024 * 1024;
const MAX_DESCRIPTION_CHARS = 10_000;

const perUser = createRateLimiter(HOUR_MS, 20);
const perAnonIp = createRateLimiter(HOUR_MS, 3);
const anonTotal = createRateLimiter(HOUR_MS, 10);

interface Report {
	description: string;
	context: Record<string, string>;
	image?: { data: Uint8Array; name: string; type: string };
}

class ReportError extends Error {}

/** Nur echte JPEG-/PNG-Daten werden als Screenshot angenommen. */
function imageType(data: Uint8Array): string | null {
	if (data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff) return 'image/jpeg';
	if (data[0] === 0x89 && data[1] === 0x50 && data[2] === 0x4e && data[3] === 0x47) return 'image/png';
	return null;
}

function contextFrom(value: unknown): Record<string, string> {
	if (typeof value === 'string') {
		try {
			return contextFrom(JSON.parse(value));
		} catch {
			return {};
		}
	}
	if (value == null || typeof value !== 'object') return {};
	const out: Record<string, string> = {};
	for (const [k, v] of Object.entries(value)) if (typeof v === 'string') out[k] = v.slice(0, 200);
	return out;
}

function screenshotFrom(data: Uint8Array, name: string): Report['image'] {
	if (data.byteLength === 0) return undefined;
	const type = imageType(data);
	if (!type) throw new ReportError('Als Screenshot werden nur JPEG- oder PNG-Bilder akzeptiert.');
	return { data, name, type };
}

/**
 * Liest die Meldung aus JSON (native Apps) oder multipart/form-data (Web).
 * Die Apps schicken JSON, weil SvelteKit Formular-POSTs ohne passenden
 * Origin-Header als Cross-Site-Anfrage ablehnt und native Clients keinen
 * Origin senden. JSON: { description, context: {…}, screenshot?: base64 }.
 */
async function parseReport(bytes: Uint8Array<ArrayBuffer>, contentType: string): Promise<Report> {
	if (contentType.toLowerCase().startsWith('application/json')) {
		let body: { description?: unknown; context?: unknown; screenshot?: unknown };
		try {
			body = JSON.parse(new TextDecoder().decode(bytes));
		} catch {
			throw new ReportError('Ungültiges JSON.');
		}
		const description = typeof body.description === 'string' ? body.description.trim() : '';
		const image =
			typeof body.screenshot === 'string' && body.screenshot.length > 0
				? screenshotFrom(new Uint8Array(Buffer.from(body.screenshot, 'base64')), 'screenshot.jpg')
				: undefined;
		return { description, context: contextFrom(body.context), image };
	}

	let form: FormData;
	try {
		form = await new Response(new Blob([bytes]), { headers: { 'content-type': contentType } }).formData();
	} catch {
		throw new ReportError('Erwartet werden JSON oder Formulardaten.');
	}
	const file = form.get('screenshot');
	if (file != null && !(file instanceof File)) throw new ReportError('Der Screenshot muss eine Datei sein.');
	return {
		description: String(form.get('description') ?? '').trim(),
		context: contextFrom(form.get('context')),
		image: file instanceof File ? screenshotFrom(new Uint8Array(await file.arrayBuffer()), file.name || 'screenshot.jpg') : undefined
	};
}

function tooMany(): Response {
	return json(
		{ ok: false, error: 'Zu viele Meldungen. Bitte später erneut versuchen.' },
		{ status: 429 }
	);
}

/** Erste nicht leere Zeile als Issue-Titel (Forgejo-Titelgrenze ~70 Zeichen). */
function deriveTitle(description: string): string {
	const line = description
		.split('\n')
		.map((l) => l.trim())
		.find((l) => l.length > 0);
	if (!line) return 'Bugreport aus der App';
	return line.length > 70 ? `${line.slice(0, 69)}…` : line;
}

/** Metadaten-Fußzeile aus dem von der App gesendeten Kontext. */
function metaFooter(ctx: Record<string, string>): string {
	const parts: string[] = [];
	const app = [ctx.app, ctx.version].filter(Boolean).join(' ');
	if (app) parts.push(`App: ${app}`);
	const os = [ctx.device, ctx.os].filter(Boolean).join(', ');
	if (os) parts.push(`Gerät: ${os}`);
	if (ctx.server) parts.push(`Server: ${ctx.server}`);
	if (ctx.time) parts.push(`Gemeldet: ${ctx.time}`);
	return parts.length ? `\n\n---\n${parts.map((p) => `*${p}*`).join('\n')}\n` : '';
}

export const POST = async ({ request, locals }) => {
	if (!forgejoConfigured()) {
		return json({ ok: false, error: 'Feedback ist auf dem Server nicht eingerichtet (FORGEJO_TOKEN).' }, { status: 503 });
	}

	const user = locals.user;
	if (user) {
		if (perUser(user.id)) return tooMany();
	} else {
		// Erst die IP prüfen, dann den globalen Topf: so verbraucht eine
		// einzelne IP über ihrem Limit nicht das Kontingent aller anderen.
		if (perAnonIp(clientIp(request)) || anonTotal('anon')) return tooMany();
	}

	let report: Report;
	try {
		const bytes = await readBodyBytes(request, user ? MAX_BODY_USER : MAX_BODY_ANON);
		report = await parseReport(bytes, request.headers.get('content-type') ?? '');
	} catch (e) {
		if (e instanceof BodyTooLargeError) {
			return json({ ok: false, error: 'Anfrage zu groß.' }, { status: 413 });
		}
		const message = e instanceof ReportError ? e.message : 'Ungültige Meldung.';
		return json({ ok: false, error: message }, { status: 400 });
	}

	const { description, context, image } = report;
	if (!description) {
		return json({ ok: false, error: 'Bitte kurz beschreiben, was nicht funktioniert.' }, { status: 400 });
	}
	if (description.length > MAX_DESCRIPTION_CHARS) {
		return json({ ok: false, error: 'Die Beschreibung ist zu lang.' }, { status: 400 });
	}

	try {
		const issue = await createIssue(deriveTitle(description), description + metaFooter(context), {
			// Nur Meldungen angemeldeter Nutzer dürfen den Bugfix-Agenten auslösen.
			autofix: user != null
		});
		if (image) {
			// Upload-Fehler sollen die Meldung nicht am Ankommen hindern.
			await uploadAttachment(issue.index, image).catch(() => null);
		}
		return json({ ok: true, url: issue.url, index: issue.index });
	} catch (e) {
		const message = e instanceof Error ? e.message : String(e);
		console.error('[feedback] Issue konnte nicht angelegt werden:', message);
		const unreachable = message.includes('nicht erreichbar');
		return json(
			{
				ok: false,
				error: unreachable
					? 'Forgejo ist gerade nicht erreichbar.'
					: 'Die Meldung konnte nicht angelegt werden.'
			},
			{ status: unreachable ? 502 : 500 }
		);
	}
};
