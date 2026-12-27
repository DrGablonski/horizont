// Statische Projektregeln, die früher nur als Prosa in README/Design-Docs
// standen. Schlägt ein Check fehl, nennt die Meldung Datei und Zeile.
import { describe, expect, it } from 'bun:test';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { grep, ROOT, read, walk } from './files';

const src = walk('src', f => /\.(ts|svelte|js)$/.test(f));
const svelteAndCss = walk('src', f => /\.(svelte|css|html)$/.test(f));
const pkg = JSON.parse(read('package.json')) as {
	dependencies?: Record<string, string>;
	devDependencies?: Record<string, string>;
};
const deps = Object.keys({ ...pkg.dependencies, ...pkg.devDependencies });

describe('Web-Architektur', () => {
	it('SPA: keine serverseitigen Load-Funktionen, ssr aus', () => {
		const serverLoads = walk('src/routes', f => /\+(page|layout)\.server\.ts$/.test(f));
		expect(serverLoads).toEqual([]);
		expect(read('src/routes/+layout.ts')).toMatch(/export const ssr = false/);
	});

	it('Svelte 5 Runes sind per Compiler erzwungen', () => {
		expect(read('svelte.config.js')).toMatch(/runes:\s*true/);
	});
});

describe('UI-Regeln', () => {
	it('keine Browser-Dialoge (ConfirmDialog bzw. Undo-Toast nutzen)', () => {
		const code = grep(src, /(^|[^\w.])(window\.)?(confirm|alert|prompt)\(/).filter(
			hit => !/:\d+: (\/\/|\*|\/\*)/.test(hit)
		);
		expect(code).toEqual([]);
	});

	it('Kursivschrift nur für den Manrope-Begleittext des Mac-Designs', () => {
		const desktop = 'src/lib/desktop/desktop.css';
		const italic = /\b(?:italic|oblique)\b|<em[\s>]/;
		const otherFiles = svelteAndCss.filter(f => f !== desktop);
		expect(grep(otherFiles, italic)).toEqual([]);
		const css = read(desktop);
		const accent =
			/(^|\n)(\.hz \.script\s*\{\s*)font:\s*italic 24px\s*\/\s*1\.2 Georgia,\s*"Times New Roman",\s*serif;/;
		expect(css).toMatch(accent);
		expect(css.replace(accent, '$1$2')).not.toMatch(italic);
	});

	it('Icons nur aus @lucide/svelte', () => {
		const iconPkgs = deps.filter(d => /icon|fortawesome|heroicons|phosphor|tabler/i.test(d));
		expect(iconPkgs).toEqual([]);
		expect(deps).toContain('@lucide/svelte');
	});

	it('Inter und Manrope lokal gebündelt, keine Fonts aus dem Netz', () => {
		for (const file of ['Manrope-Bold.ttf', 'Manrope-OFL.txt']) {
			expect(existsSync(join(ROOT, 'static/fonts', file))).toBe(true);
		}
		const desktop = read('src/lib/desktop/desktop.css');
		expect(
			[...desktop.matchAll(/@font-face\s*\{([^}]+)\}/g)].map(([, body]) => body.match(/src:\s*([^;]+);/)?.[1])
		).toEqual(['url("/fonts/Manrope-Bold.ttf") format("truetype")']);
		expect(deps.filter(d => d.startsWith('@fontsource'))).toEqual(['@fontsource-variable/inter']);
		expect(grep(svelteAndCss, /fonts\.(googleapis|gstatic)\.com|use\.typekit|fonts\.bunny/)).toEqual([]);
		expect(read('src/app.css')).toMatch(/--font-sans:\s*'Inter Variable'/);
	});
});

// ── Farbpalette (src/app.css) ─────────────────────────────────────────────

/** Relative Luminanz (WCAG) einer oklch()-Farbe. */
function luminance(oklch: string): number {
	const m = oklch.match(/oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)/);
	if (!m) throw new Error(`keine oklch-Farbe: ${oklch}`);
	const [L, C, h] = [Number(m[1]), Number(m[2]), (Number(m[3]) * Math.PI) / 180];
	const a = C * Math.cos(h);
	const b = C * Math.sin(h);
	const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
	const mm = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
	const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
	const clamp = (x: number) => Math.min(1, Math.max(0, x));
	const R = clamp(4.0767416621 * l - 3.3077115913 * mm + 0.2309699292 * s);
	const G = clamp(-1.2684380046 * l + 2.6097574011 * mm - 0.3413193965 * s);
	const B = clamp(-0.0041960863 * l - 0.7034186147 * mm + 1.707614701 * s);
	return 0.2126 * R + 0.7152 * G + 0.0722 * B;
}

function contrast(x: string, y: string): number {
	const [a, b] = [luminance(x), luminance(y)].sort((p, q) => q - p);
	return (a + 0.05) / (b + 0.05);
}

/** Token-Werte eines CSS-Blocks (`:root {` bzw. `.dark {`). */
function tokens(block: string): Record<string, string> {
	const css = read('src/app.css');
	const start = css.indexOf(`${block} {`);
	if (start < 0) throw new Error(`Block ${block} fehlt in app.css`);
	const body = css.slice(start, css.indexOf('}', start));
	return Object.fromEntries([...body.matchAll(/--([\w-]+):\s*([^;]+);/g)].map(m => [m[1], m[2].trim()]));
}

describe.each([':root', '.dark'])('Palette %s', block => {
	const t = tokens(block);
	const colors = Object.entries(t).filter(([, v]) => v.startsWith('oklch('));

	// Halbtransparente Overlays (oklch(1 0 0 / 10%) für Ränder) sind erlaubt — verboten sind
	// deckende Flächen- und Textfarben.
	it('keine reinen Schwarz-/Weißwerte', () => {
		const pure = colors
			.filter(([, v]) => !v.includes('/'))
			.filter(([, v]) => /#fff\b|#000\b|\bwhite\b|\bblack\b/i.test(v) || /oklch\(\s*(1|0)(\.0+)?\s+0(\.0+)?\s/.test(v));
		expect(pure).toEqual([]);
		expect(Object.values(t).filter(v => /^(#fff(fff)?|#000(000)?|white|black)$/i.test(v))).toEqual([]);
	});

	it.each([
		['foreground', 'background'],
		['card-foreground', 'card'],
		['muted-foreground', 'card'],
		['primary-foreground', 'primary']
	])('Kontrast %s auf %s ≥ 4.5:1', (fg, bg) => {
		expect(contrast(t[fg], t[bg])).toBeGreaterThanOrEqual(4.5);
	});
});

describe('Code-Hygiene', () => {
	it('keine TODO/FIXME-Kommentare im Produktcode', () => {
		const files = [...src, 'mcp-server/index.mjs'];
		expect(grep(files, /\b(TODO|FIXME|HACK)\b/)).toEqual([]);
	});

	it('Tests laufen mit bun test, nicht Vitest (Vitest stirbt im oven/bun-CI-Image)', () => {
		expect(deps.filter(d => d.includes('vitest'))).toEqual([]);
		const tests = walk('tests', f => f.endsWith('.test.ts'));
		expect(grep(tests, /from ['"]vitest['"]/)).toEqual([]);
		for (const f of tests) expect(`${f}: ${read(f).includes("from 'bun:test'")}`).toBe(`${f}: true`);
	});
});

describe('CI', () => {
	it('Workflows liegen in .forgejo/workflows (Forgejo ignoriert .gitea/ teilweise)', () => {
		expect(existsSync(join(ROOT, '.gitea'))).toBe(false);
		const ci = read('.forgejo/workflows/ci.yml');
		for (const step of ['bun install --frozen-lockfile', 'bun run check', 'bun run test', 'bun run lint']) {
			expect(ci).toContain(step);
		}
	});

	it('CI baut die Headless-Variante (scripts/headless.sh + bun run build)', () => {
		expect(read('.forgejo/workflows/ci.yml')).toContain('sh scripts/headless.sh && bun run build');
	});
});

describe('Headless-Build', () => {
	it('src/headless enthält Layout und Seite der Admin-Oberfläche', () => {
		expect(existsSync(join(ROOT, 'src/headless/+layout.svelte'))).toBe(true);
		expect(existsSync(join(ROOT, 'src/headless/+page.svelte'))).toBe(true);
	});

	it('alle vom Skript gelöschten und kopierten Pfade existieren', () => {
		const script = read('scripts/headless.sh');
		const rmBlock = script.match(/rm -rf \\\n((?:\t[^\n]*\\\n)*\t[^\n]*)/);
		expect(rmBlock).not.toBeNull();
		const deleted = (rmBlock as RegExpMatchArray)[1]
			.split('\n')
			.map(line => line.trim().replace(/ \\$/, '').trim())
			.filter(Boolean);
		const copied = [...script.matchAll(/^cp (\S+) (\S+)$/gm)].map(m => [m[1] as string, m[2] as string]);
		expect(deleted.length).toBeGreaterThan(0);
		expect(copied.length).toBe(2);
		for (const path of [...deleted, ...copied.flat()]) {
			expect(existsSync(join(ROOT, path))).toBe(true);
		}
	});

	it('Headless-Dateien importieren nichts aus gelöschten Routen', () => {
		for (const file of ['src/headless/+layout.svelte', 'src/headless/+page.svelte']) {
			const imports = [...read(file).matchAll(/from\s+'([^']+)'/g)].map(m => m[1] as string);
			// Erlaubt sind nur Aliasse ($lib/$app/$server), npm-Pakete (ohne /
			// und ohne ./), @lucide/svelte-Icons und ../app.css. Relative Imports
			// auf Seitengerüst oder /routes/-Pfade wären im headless Baum nicht
			// mehr vorhanden.
			const allowed = (spec: string) =>
				spec.startsWith('$lib') ||
				spec.startsWith('$app') ||
				spec.startsWith('$server') ||
				spec === '../app.css' ||
				spec.startsWith('@lucide/svelte/') ||
				(!spec.startsWith('.') && !spec.startsWith('/') && !spec.startsWith('@') && !spec.includes('/'));
			expect(imports.filter(spec => !allowed(spec))).toEqual([]);
			expect(imports.filter(spec => spec.includes('/routes/'))).toEqual([]);
		}
	});
});

describe('Apple-Apps', () => {
	it('API-Modelle/-Client gibt es genau einmal (Packages/HorizontKit), keine Kopien je App', () => {
		const swift = ['apple', 'ipad', 'iphone', 'Packages'].flatMap(d => walk(d, f => f.endsWith('.swift')));
		const copies = swift.filter(f => /\/(APIModels|APIClient)\.swift$/.test(f));
		expect(copies.every(f => f.startsWith('Packages/HorizontKit/'))).toBe(true);
		expect(copies.length).toBeGreaterThan(0);
	});
});

describe('Komponenten', () => {
	it('jede App-Komponente wird irgendwo eingebunden (keine verwaisten Sektionen)', () => {
		const components = walk('src/lib/components', f => f.endsWith('.svelte') && !f.includes('/ui/'));
		const all = walk('src', f => /\.(svelte|ts)$/.test(f));
		const orphans = components.filter(c => {
			const name = c.split('/').pop() as string;
			return !all.some(f => f !== c && read(f).includes(`/${name}'`));
		});
		expect(orphans).toEqual([]);
	});
});
