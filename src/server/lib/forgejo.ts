// Minimaler Forgejo-Client für das Feedback-Feature: legt Issues im Projekt-Repo
// an und hängt Bilder (Screenshots) als Anhänge daran.
//
// Konfiguration über Umgebungsvariablen des Containers:
//   FORGEJO_TOKEN  Zugriffsschlüssel (Required, sonst 503)
//   FORGEJO_URL    Instanz-URL        (Default: https://git.home.gho.mom)
//   FORGEJO_REPO   owner/repo         (Default: Gabriel/horizont)

export interface ForgejoIssue {
	index: number;
	url: string;
}

function config(): { base: string; repo: string; token: string } | null {
	const token = process.env.FORGEJO_TOKEN?.trim();
	if (!token) return null;
	const base = (process.env.FORGEJO_URL?.trim() || 'https://git.home.gho.mom').replace(/\/+$/, '');
	const repo = process.env.FORGEJO_REPO?.trim() || 'Gabriel/horizont';
	return { base, repo, token };
}

/** True, wenn FORGEJO_TOKEN gesetzt ist (der Endpunkt antwortet sonst 503). */
export function forgejoConfigured(): boolean {
	return config() != null;
}

async function forgejoFetch(path: string, init?: RequestInit): Promise<Response> {
	const cfg = config();
	if (!cfg) throw new Error('Feedback ist auf dem Server nicht eingerichtet.');
	let res: Response;
	try {
		res = await fetch(`${cfg.base}/api/v1${path}`, {
			signal: AbortSignal.timeout(30_000),
			...init,
			headers: {
				Authorization: `token ${cfg.token}`,
				Accept: 'application/json',
				...(init?.headers ?? {})
			}
		});
	} catch {
		throw new Error('Forgejo ist nicht erreichbar.');
	}
	return res;
}

// Label-Ids werden pro Prozess gepuffert (Lookup spart Request je Feedback).
let bugLabelId: number | null = null;

/** Id des Labels „bug“, bei Bedarf neu angelegt. */
async function bugLabel(): Promise<number | null> {
	if (bugLabelId != null) return bugLabelId;
	const cfg = config();
	if (!cfg) return null;
	try {
		const list = await forgejoFetch(`/repos/${cfg.repo}/labels?limit=50`);
		if (list.ok) {
			const labels = (await list.json()) as Array<{ id: number; name: string }>;
			const found = labels.find((l) => l.name.toLowerCase() === 'bug');
			if (found) {
				bugLabelId = found.id;
				return bugLabelId;
			}
		}
		// Forgejo erwartet das Label-Feld als „name“ (nicht „title“ wie bei Gitea).
		const created = await forgejoFetch(`/repos/${cfg.repo}/labels`, {
			method: 'POST',
			headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ name: 'bug', color: '#d73a4a' })
		});
		if (created.ok) {
			const label = (await created.json()) as { id: number };
			bugLabelId = label.id;
			return bugLabelId;
		}
	} catch {
		/* Label ist verzichtbar: Issue entsteht notfalls ohne. */
	}
	return null;
}

/**
 * Legt ein Issue an (Titel + Markdown-Body, Label „bug“ wenn verfügbar)
 * und liefert Index + Web-URL des Issues zurück.
 */
export async function createIssue(title: string, body: string): Promise<ForgejoIssue> {
	const cfg = config();
	if (!cfg) throw new Error('Feedback ist auf dem Server nicht eingerichtet.');
	const label = await bugLabel();
	const res = await forgejoFetch(`/repos/${cfg.repo}/issues`, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({ title, body, labels: label != null ? [label] : [] })
	});
	if (!res.ok) {
		const detail = await res.text().catch(() => '');
		throw new Error(`Forgejo nahm das Issue nicht an (HTTP ${res.status}). ${detail.slice(0, 200)}`);
	}
	const issue = (await res.json()) as { number: number; html_url: string };
	return { index: issue.number, url: issue.html_url };
}

/**
 * Lädt ein Bild als Anhang an ein Issue hoch. Scheitert der Upload, werfen
 * die Aufrufer nicht — das Issue existiert dann nur ohne Screenshot.
 */
export async function uploadAttachment(
	index: number,
	file: { data: Uint8Array; name: string; type: string }
): Promise<string | null> {
	const cfg = config();
	if (!cfg) return null;
	const form = new FormData();
	form.append(
		'attachment',
		new Blob([file.data as BlobPart], { type: file.type || 'image/jpeg' }),
		file.name
	);
	const res = await forgejoFetch(`/repos/${cfg.repo}/issues/${index}/assets?name=${encodeURIComponent(file.name)}`, {
		method: 'POST',
		body: form
	});
	if (!res.ok) return null;
	const asset = (await res.json().catch(() => null)) as { browser_download_url?: string } | null;
	return asset?.browser_download_url ?? null;
}
