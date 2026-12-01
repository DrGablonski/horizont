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
// Felder:
//   description  Pflichttext, was kaputt ist (die erste Zeile wird der Titel)
//   context      optionales JSON: App-Version, iOS, Gerät, Server-URL, Zeit
//   screenshot   optionales Bild (image/*)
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

/** Metadaten-Fußzeile aus dem von der App gesendeten context-JSON. */
function metaFooter(raw: FormDataEntryValue | null): string {
	const parts: string[] = [];
	try {
		const ctx = raw ? (JSON.parse(String(raw)) as Record<string, string>) : {};
		const app = [ctx.app, ctx.version].filter(Boolean).join(' ');
		if (app) parts.push(`App: ${app}`);
		const os = [ctx.device, ctx.os].filter(Boolean).join(', ');
		if (os) parts.push(`Gerät: ${os}`);
		if (ctx.server) parts.push(`Server: ${ctx.server}`);
		if (ctx.time) parts.push(`Gemeldet: ${ctx.time}`);
	} catch {
		/* kaputtes context-JSON ignorieren — der Meldungstext zählt */
	}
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

	let form: FormData;
	try {
		const bytes = await readBodyBytes(request, user ? MAX_BODY_USER : MAX_BODY_ANON);
		form = await new Response(new Blob([bytes]), {
			headers: { 'content-type': request.headers.get('content-type') ?? '' }
		}).formData();
	} catch (e) {
		if (e instanceof BodyTooLargeError) {
			return json({ ok: false, error: 'Anfrage zu groß.' }, { status: 413 });
		}
		return json({ ok: false, error: 'Erwartet werden Formulardaten (multipart/form-data).' }, { status: 400 });
	}

	const description = String(form.get('description') ?? '').trim();
	if (!description) {
		return json({ ok: false, error: 'Bitte kurz beschreiben, was nicht funktioniert.' }, { status: 400 });
	}
	if (description.length > MAX_DESCRIPTION_CHARS) {
		return json({ ok: false, error: 'Die Beschreibung ist zu lang.' }, { status: 400 });
	}

	const file = form.get('screenshot');
	if (file != null && !(file instanceof File)) {
		return json({ ok: false, error: 'Der Screenshot muss eine Datei sein.' }, { status: 400 });
	}
	if (file instanceof File && file.size > 0 && !file.type.startsWith('image/')) {
		return json({ ok: false, error: 'Als Screenshot werden nur Bilder akzeptiert.' }, { status: 400 });
	}

	try {
		const issue = await createIssue(deriveTitle(description), description + metaFooter(form.get('context')));
		if (file instanceof File && file.size > 0) {
			// Upload-Fehler sollen die Meldung nicht am Ankommen hindern.
			await uploadAttachment(issue.index, {
				data: new Uint8Array(await file.arrayBuffer()),
				name: file.name || 'screenshot.jpg',
				type: file.type || 'image/jpeg'
			}).catch(() => null);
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
