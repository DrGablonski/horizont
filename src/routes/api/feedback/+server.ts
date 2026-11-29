// POST /api/feedback — „Fehler melden" aus den Apps (multipart/form-data).
//
// Öffentlicher Endpunkt (siehe hooks.server.ts): der Feedback-Button soll auch
// am Login-Screen funktionieren, wenn eine Session fehlt. Einziger Tester ist
// der Betreiber selbst, daher bewusst ohne Login und Rate-Limit.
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

export const POST = async ({ request }) => {
	if (!forgejoConfigured()) {
		return json({ ok: false, error: 'Feedback ist auf dem Server nicht eingerichtet (FORGEJO_TOKEN).' }, { status: 503 });
	}

	let form: FormData;
	try {
		form = await request.formData();
	} catch {
		return json({ ok: false, error: 'Erwartet werden Formulardaten (multipart/form-data).' }, { status: 400 });
	}

	const description = String(form.get('description') ?? '').trim();
	if (!description) {
		return json({ ok: false, error: 'Bitte kurz beschreiben, was nicht funktioniert.' }, { status: 400 });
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
		const message = e instanceof Error ? e.message : 'Unbekannter Fehler';
		const status = message.includes('nicht erreichbar') ? 502 : 500;
		return json({ ok: false, error: message }, { status });
	}
};
