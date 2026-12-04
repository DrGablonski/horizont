// Kleine Helfer für die statischen Architektur-Checks.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

export const ROOT = join(import.meta.dir, '..', '..');

/** Alle Dateien unter `dir` (relativ zum Repo), ohne node_modules/Build-Ordner. */
export function walk(dir: string, filter: (path: string) => boolean = () => true): string[] {
	const out: string[] = [];
	const abs = join(ROOT, dir);
	for (const name of readdirSync(abs)) {
		if (name === 'node_modules' || name === '.svelte-kit' || name === 'build' || name === '.build') continue;
		const full = join(abs, name);
		const rel = relative(ROOT, full);
		if (statSync(full).isDirectory()) out.push(...walk(rel, filter));
		else if (filter(rel)) out.push(rel);
	}
	return out;
}

export function read(path: string): string {
	return readFileSync(join(ROOT, path), 'utf8');
}

/** Treffer als „datei:zeile: text“, damit Fehlermeldungen direkt klickbar sind. */
export function grep(files: string[], re: RegExp): string[] {
	const hits: string[] = [];
	for (const f of files) {
		read(f)
			.split('\n')
			.forEach((line, i) => {
				if (re.test(line)) hits.push(`${f}:${i + 1}: ${line.trim()}`);
			});
	}
	return hits;
}
