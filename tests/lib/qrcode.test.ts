// QR-Encoder (src/lib/qrcode.ts): Struktur der Matrix, Reed-Solomon-Teilbarkeit
// und Roundtrip-Dekodierung. Dekodiert wird über alle 8 Masken
// (Rückwärts-XOR + Zickzack-Lesen + De-Interleaving); die richtige Maske muss
// unter den plausiblen Ergebnissen enthalten sein.
import { describe, expect, it } from 'bun:test';
import { encodeQr, maskCondition, maxQrBytes, type QrMatrix, rsGenerator, rsRemainder } from '$lib/qrcode';

/** Blockstruktur der Versionen 1–5 (Level M), wie in qrcode.ts. */
const VERSION_TABLE = [
	{ size: 21, blocks: 1, dataCodewords: 16, ecPerBlock: 10 },
	{ size: 25, blocks: 1, dataCodewords: 28, ecPerBlock: 16 },
	{ size: 29, blocks: 1, dataCodewords: 44, ecPerBlock: 26 },
	{ size: 33, blocks: 2, dataCodewords: 64, ecPerBlock: 18 },
	{ size: 37, blocks: 2, dataCodewords: 86, ecPerBlock: 24 }
];

/** Verschränkte Codewörter (Daten + EC im Zickzack) wieder in Daten-Bytes entflechten. */
function deinterleave(stream: number[], vt: (typeof VERSION_TABLE)[number]): number[] {
	const lengths = Array.from({ length: vt.blocks }, (_, i) => {
		const shortLen = Math.floor(vt.dataCodewords / vt.blocks);
		const numLong = vt.dataCodewords % vt.blocks;
		return shortLen + (i < numLong ? 1 : 0);
	});
	const dataBlocks: number[][] = Array.from({ length: vt.blocks }, () => []);
	let idx = 0;
	const maxLen = Math.max(...lengths);
	for (let i = 0; i < maxLen; i++) {
		for (let b = 0; b < vt.blocks; b++) {
			if (i < lengths[b]) dataBlocks[b].push(stream[idx++]);
		}
	}
	return dataBlocks.flat();
}

/** Alle plausiblen Dekodierungen (Mode 0100, gültiges UTF-8-Payload). */
function decodeCandidates(matrix: QrMatrix): string[] {
	const vt = VERSION_TABLE.find(v => v.size === matrix.size);
	if (!vt) return [];
	const size = matrix.size;
	const out: string[] = [];
	for (let mask = 0; mask < 8; mask++) {
		// Maske zurückdrehen (XOR ist idempotent), nur auf Datenmoduln.
		const cells: boolean[][] = matrix.modules.map((row, y) =>
			row.map((v, x) => (!matrix.functions[y][x] && maskCondition(mask, x, y) ? !v : v))
		);
		// Zickzack-Lesen (Rückwärts der Platzierung), Funktionsmodule auslassen.
		const bits: number[] = [];
		for (let right = size - 1; right >= 1; right -= 2) {
			if (right === 6) right = 5;
			for (let vert = 0; vert < size; vert++) {
				for (let j = 0; j < 2; j++) {
					const x = right - j;
					const upward = ((right + 1) & 2) === 0;
					const y = upward ? size - 1 - vert : vert;
					if (!matrix.functions[y][x]) bits.push(cells[y][x] ? 1 : 0);
				}
			}
		}
		const stream: number[] = [];
		for (let i = 0; i + 8 <= bits.length; i += 8) {
			let b = 0;
			for (let k = 0; k < 8; k++) b = (b << 1) | bits[i + k];
			stream.push(b);
		}
		// Entflechten, dann Bit-Generator: Mode (4 Bit), Länge (8 Bit), Payload ab Bit 12 —
		// die Payload ist nicht byte-aligned, daher Bit-extraktion.
		const data = deinterleave(stream, vt);
		const dataBits: number[] = [];
		for (const b of data) for (let k = 7; k >= 0; k--) dataBits.push((b >>> k) & 1);
		const getBits = (start: number, len: number): number => {
			let v = 0;
			for (let k = 0; k < len; k++) v = (v << 1) | dataBits[start + k];
			return v;
		};
		if (getBits(0, 4) !== 0b0100) continue;
		const count = getBits(4, 8);
		if (count === 0 || 12 + count * 8 > dataBits.length) continue;
		const payload: number[] = [];
		for (let i = 0; i < count; i++) payload.push(getBits(12 + i * 8, 8));
		try {
			out.push(new TextDecoder('utf-8', { fatal: true }).decode(new Uint8Array(payload)));
		} catch {
			// Falsche Maske → ungültiges UTF-8, übersprungen.
		}
	}
	return out;
}

function roundtrip(text: string): void {
	const matrix = encodeQr(text);
	expect(matrix).not.toBeNull();
	expect(decodeCandidates(matrix!).includes(text)).toBe(true);
}

describe('qrcode – Reed-Solomon', () => {
	it('Codewort (Daten + EC) ist durch den Generator teilbar', () => {
		const data = new Uint8Array([0x40, 0xe6, 0x26, 0x26, 0x26, 0x20]);
		const gen = rsGenerator(10);
		expect(gen.length).toBe(11);
		const ec = rsRemainder(data, gen);
		expect(ec.length).toBe(10);
		const codeword = new Uint8Array([...data, ...ec]);
		expect(rsRemainder(codeword, gen)).toEqual(new Uint8Array(10));
	});
});

describe('qrcode – Struktur', () => {
	it('Kapazitätsgrenze: 84 Bytes (Version 5), darüber null', () => {
		expect(maxQrBytes()).toBe(84);
		expect(encodeQr('a'.repeat(84))?.size).toBe(37);
		expect(encodeQr('a'.repeat(85))).toBeNull();
	});

	it('Versionen 1–5: Größen und Byte-Kapazität (14/26/42/62/84)', () => {
		expect(encodeQr('a'.repeat(14))?.size).toBe(21);
		expect(encodeQr('a'.repeat(15))?.size).toBe(25);
		expect(encodeQr('a'.repeat(26))?.size).toBe(25);
		expect(encodeQr('a'.repeat(27))?.size).toBe(29);
		expect(encodeQr('a'.repeat(42))?.size).toBe(29);
		expect(encodeQr('a'.repeat(43))?.size).toBe(33);
		expect(encodeQr('a'.repeat(62))?.size).toBe(33);
		expect(encodeQr('a'.repeat(63))?.size).toBe(37);
	});

	it('Finder-Muster und dunkles Modul', () => {
		const m = encodeQr('http://x.test')!;
		const size = m.size;
		// Finder oben links: Zentrum dunkel, Ring 2 hell, Außenring dunkel, Trennfläche hell.
		expect(m.modules[3][3]).toBe(true);
		expect(m.modules[3][1]).toBe(false);
		expect(m.modules[0][0]).toBe(true);
		expect(m.modules[0][7]).toBe(false); // Trennfläche
		// Timing-Muster (Zeile 6): gerade Spalten dunkel.
		expect(m.modules[6][8]).toBe(true);
		expect(m.modules[6][9]).toBe(false);
		// Dunkles Modul bei (size−8, 8).
		expect(m.modules[size - 8][8]).toBe(true);
		// Funktionsmodule sind genau die Randbereiche.
		expect(m.functions[3][3]).toBe(true);
	});

	it('Ausrichtungsmuster ab Version 2, zentriert bei (size−7, size−7)', () => {
		const m = encodeQr('a'.repeat(15))!;
		const c = m.size - 7;
		expect(m.modules[c][c]).toBe(true); // Zentrum dunkel
		expect(m.modules[c - 1][c]).toBe(false); // heller Ring
		expect(m.functions[c][c]).toBe(true);
	});

	it('Roundtrips über alle Versionen 1–5', () => {
		// Die Maske wählt encodeQr intern per Strafwerteknung; der Roundtrip
		// muss unabhängig davon für jede Version funktionieren.
		for (const n of [5, 14, 20, 40, 60, 84]) roundtrip('b'.repeat(n));
	});
});

describe('qrcode – Roundtrip', () => {
	it('typische Server-Adressen', () => {
		roundtrip('http://localhost:8917');
		roundtrip('http://192.168.1.10:8917');
		roundtrip('https://kalender.example.com');
	});

	it('UTF-8: Länge zählt in Bytes, nicht in Zeichen', () => {
		// 15 Zeichen, aber 18 Bytes (ä/ö/ü je 2 Bytes) → Version 2.
		const text = 'http://x.de/äöü';
		expect(new TextEncoder().encode(text).length).toBe(18);
		expect(encodeQr(text)?.size).toBe(25);
		roundtrip(text);
	});

	it('Grenzfall: genau 84 Bytes und Leerstring', () => {
		roundtrip('c'.repeat(84));
		const empty = encodeQr('');
		expect(empty).not.toBeNull(); // 0 Bytes passen in Version 1
		expect(empty!.size).toBe(21);
	});
});
