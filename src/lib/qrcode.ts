// QR-Codierung ohne Abhängigkeiten: Byte-Modus, Fehlerkorrektur Level M,
// Versionen 1–5 (14–84 Bytes UTF-8) — ausreichend für Server-Adressen wie
// „http://192.168.1.10:8917". Nach ISO/IEC 18004; GF(256)-Arithmetik mit
// Polynom 0x11D, Reed-Solomon-Generator und BCH(15,5) für die Format-Infos.
//
// Bewusst compact gehalten (keine ECI, kein Numeric/Alphanumeric-Modus, keine
// Version-Info-Blöcke ab V7): Die Adresse ist ASCII, 84 Bytes reichen.

/** Fehlerkorrektur Level M ⇒ Format-Bits 00 (zweifaches Bit-Muster). */
const FORMAT_LEVEL_M = 0b00;

interface QrVersion {
	version: number;
	size: number;
	/** Daten-Codewörter gesamt (ohne EC). */
	dataCodewords: number;
	/** EC-Codewörter pro Block. */
	ecPerBlock: number;
	/** Anzahl der Blöcke (Daten + EC werden verschachtelt). */
	blocks: number;
}

/**
 * Versionen 1–5, Level M. Die Byte-Kapazität ist
 * floor((dataCodewords·8 − 4 − 8)/8) = 14/26/42/62/84 Bytes.
 */
const VERSIONS: QrVersion[] = [
	{ version: 1, size: 21, dataCodewords: 16, ecPerBlock: 10, blocks: 1 },
	{ version: 2, size: 25, dataCodewords: 28, ecPerBlock: 16, blocks: 1 },
	{ version: 3, size: 29, dataCodewords: 44, ecPerBlock: 26, blocks: 1 },
	{ version: 4, size: 33, dataCodewords: 64, ecPerBlock: 18, blocks: 2 },
	{ version: 5, size: 37, dataCodewords: 86, ecPerBlock: 24, blocks: 2 }
];

export interface QrMatrix {
	size: number;
	/** true = dunkles Modul; modules[y][x]. */
	modules: boolean[][];
	/** true = Funktionsmodul (Finder/Timing/Ausrichtung/Format/reserviert). */
	functions: boolean[][];
}

// ── GF(256)-Arithmetik ─────────────────────────────────────────────────────

const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
{
	let x = 1;
	for (let i = 0; i < 255; i++) {
		GF_EXP[i] = x;
		GF_LOG[x] = i;
		x <<= 1;
		if (x & 0x100) x ^= 0x11d;
	}
	for (let i = 255; i < 512; i++) GF_EXP[i] = GF_EXP[i - 255];
}

function gfMul(a: number, b: number): number {
	if (a === 0 || b === 0) return 0;
	return GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

/**
 * Reed-Solomon-Generatorpolynoms vom Grad `deg` (höchster Grad zuerst, führt mit 1).
 * Exportiert für Tests (Teilbarkeits-Eigenschaft des Codeworts).
 */
export function rsGenerator(deg: number): number[] {
	let poly = [1];
	for (let i = 0; i < deg; i++) {
		const next = new Array<number>(poly.length + 1).fill(0);
		for (let j = 0; j < poly.length; j++) {
			next[j] ^= poly[j]; // · x
			next[j + 1] ^= gfMul(poly[j], GF_EXP[i]); // · α^i
		}
		poly = next;
	}
	return poly;
}

/**
 * Rest der Polynomdivision data ÷ generator (Reed-Solomon-EC-Codewörter).
 * Exportiert für Tests (Teilbarkeits-Eigenschaft des Codeworts).
 */
export function rsRemainder(data: Uint8Array, gen: number[]): Uint8Array {
	const rem = new Uint8Array(gen.length - 1);
	for (const b of data) {
		const factor = b ^ rem[0];
		rem.copyWithin(0, 1);
		rem[rem.length - 1] = 0;
		for (let i = 0; i < rem.length; i++) rem[i] ^= gfMul(gen[i + 1], factor);
	}
	return rem;
}

// ── Datencodewörter aufbauen ───────────────────────────────────────────────

function appendBits(target: number[], value: number, length: number): void {
	for (let i = length - 1; i >= 0; i--) target.push((value >>> i) & 1);
}

/** Byte-Modus-Bitstream → Daten-Codewörter (inkl. Terminator und Padding). */
function buildDataCodewords(bytes: Uint8Array, info: QrVersion): Uint8Array {
	const totalBits = info.dataCodewords * 8;
	const bits: number[] = [];
	appendBits(bits, 0b0100, 4); // Mode: Byte
	appendBits(bits, bytes.length, 8); // Länge (Version 1–9: 8 Bit)
	for (const b of bytes) appendBits(bits, b, 8);
	appendBits(bits, 0, Math.min(4, totalBits - bits.length)); // Terminator
	while (bits.length % 8 !== 0) bits.push(0); // auf Byte-Grenze
	const pads = [0xec, 0x11];
	let padIndex = 0;
	while (bits.length < totalBits) appendBits(bits, pads[padIndex++ % 2], 8);

	const data = new Uint8Array(info.dataCodewords);
	for (let i = 0; i < bits.length; i++) data[i >> 3] |= bits[i] << (7 - (i & 7));
	return data;
}

/** Daten in Blöcke splitten, EC je Block, dann verschachteln (Daten + EC). */
function interleaveBlocks(data: Uint8Array, info: QrVersion): Uint8Array {
	const shortLen = Math.floor(info.dataCodewords / info.blocks);
	const numShort = info.dataCodewords % info.blocks;
	const dataBlocks: Uint8Array[] = [];
	const ecBlocks: Uint8Array[] = [];
	const gen = rsGenerator(info.ecPerBlock);
	let offset = 0;
	for (let i = 0; i < info.blocks; i++) {
		const len = shortLen + (i < numShort ? 1 : 0);
		const block = data.slice(offset, offset + len);
		offset += len;
		dataBlocks.push(block);
		ecBlocks.push(rsRemainder(block, gen));
	}
	const out: number[] = [];
	const maxData = Math.max(...dataBlocks.map((b) => b.length));
	for (let i = 0; i < maxData; i++) {
		for (const block of dataBlocks) if (i < block.length) out.push(block[i]);
	}
	for (const block of ecBlocks) out.push(...block);
	return new Uint8Array(out);
}

// ── Matrix: Funktionsmuster ────────────────────────────────────────────────

function drawFinder(
	modules: boolean[][],
	functions: boolean[][],
	row: number,
	col: number
): void {
	const size = modules.length;
	for (let dy = -1; dy <= 7; dy++) {
		for (let dx = -1; dx <= 7; dx++) {
			const r = row + dy;
			const c = col + dx;
			if (r < 0 || r >= size || c < 0 || c >= size) continue;
			// Chebyshev-Abstand vom Zentrum (3,3): 0/1 dunkel, 2 hell, 3 dunkel,
			// 4 = Trennfläche (hell, reserviert).
			const d = Math.max(Math.abs(dy - 3), Math.abs(dx - 3));
			modules[r][c] = d <= 3 && d !== 2;
			functions[r][c] = true;
		}
	}
}

function drawFunctionPatterns(info: QrVersion): { modules: boolean[][]; functions: boolean[][] } {
	const size = info.size;
	const modules = Array.from({ length: size }, () => new Array<boolean>(size).fill(false));
	const functions = Array.from({ length: size }, () => new Array<boolean>(size).fill(false));

	drawFinder(modules, functions, 0, 0);
	drawFinder(modules, functions, 0, size - 7);
	drawFinder(modules, functions, size - 7, 0);

	// Timing-Muster (Zeile/Spalte 6), nur wo noch keine Funktion ist.
	for (let i = 0; i < size; i++) {
		if (!functions[6][i]) {
			modules[6][i] = i % 2 === 0;
			functions[6][i] = true;
		}
		if (!functions[i][6]) {
			modules[i][6] = i % 2 === 0;
			functions[i][6] = true;
		}
	}

	// Ausrichtungsmuster: ab Version 2 genau eins, zentriert bei (size−7, size−7).
	if (info.version >= 2) {
		const center = size - 7;
		for (let dy = -2; dy <= 2; dy++) {
			for (let dx = -2; dx <= 2; dx++) {
				const d = Math.max(Math.abs(dy), Math.abs(dx));
				modules[center + dy][center + dx] = d !== 1;
				functions[center + dy][center + dx] = true;
			}
		}
	}

	// Format-Info-Flächen reservieren (Inhalte schreibt drawFormatBits).
	for (let i = 0; i <= 8; i++) {
		functions[8][i] = true;
		functions[i][8] = true;
	}
	for (let i = 0; i < 8; i++) {
		functions[8][size - 1 - i] = true;
		functions[size - 1 - i][8] = true;
	}
	// Dunkles Modul (immer dunkel, Teil der Format-Area).
	modules[size - 8][8] = true;

	return { modules, functions };
}

/**
 * Format-Infos (15 Bit, BCH(15,5) mit Generator 0x537, XOR-Maske 0x5412)
 * zweifach um die Finder legen; Bit 0 = LSB zuerst.
 */
function drawFormatBits(modules: boolean[][], size: number, mask: number): void {
	const data = (FORMAT_LEVEL_M << 3) | mask;
	let rem = data;
	for (let i = 0; i < 10; i++) rem = ((rem << 1) ^ ((rem >>> 9) * 0x537)) & 0x7fff;
	const bits = (((data << 10) | rem) ^ 0x5412) & 0x7fff;
	const bit = (i: number): number => (bits >>> i) & 1;
	const set = (r: number, c: number, v: number): void => {
		modules[r][c] = v === 1;
	};

	// Erste Kopie (oben links).
	for (let i = 0; i <= 5; i++) set(i, 8, bit(i));
	set(7, 8, bit(6));
	set(8, 8, bit(7));
	set(8, 7, bit(8));
	for (let i = 9; i < 15; i++) set(8, 14 - i, bit(i));
	// Zweite Kopie (unten links + oben rechts).
	for (let i = 0; i < 8; i++) set(8, size - 1 - i, bit(i));
	for (let i = 8; i < 15; i++) set(size - 15 + i, 8, bit(i));
	// Dunkles Modul.
	modules[size - 8][8] = true;
}

// ── Masking ────────────────────────────────────────────────────────────────

/**
 * Maskenbedingung (x = Spalte, y = Zeile) — nur auf Nicht-Funktionsmoduln.
 * Exportiert, damit Tests das Maskieren rückgängig machen können.
 */
export function maskCondition(mask: number, x: number, y: number): boolean {
	switch (mask) {
		case 0:
			return (x + y) % 2 === 0;
		case 1:
			return y % 2 === 0;
		case 2:
			return x % 3 === 0;
		case 3:
			return (x + y) % 3 === 0;
		case 4:
			return (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0;
		case 5:
			return ((x * y) % 2) + ((x * y) % 3) === 0;
		case 6:
			return (((x + y) % 2) + ((x * y) % 3)) % 2 === 0;
		default:
			return (((x + y) % 3) + ((x * y) % 2)) % 2 === 0;
	}
}

function applyMask(modules: boolean[][], functions: boolean[][], mask: number): void {
	for (let y = 0; y < modules.length; y++) {
		for (let x = 0; x < modules.length; x++) {
			if (!functions[y][x] && maskCondition(mask, x, y)) modules[y][x] = !modules[y][x];
		}
	}
}

/** Strafwerteknung über die vier Regeln der ISO 18004 (niedriger = besser). */
function penaltyScore(modules: boolean[][], size: number): number {
	let score = 0;

	// Regel 1: Läufe ≥ 5 gleicher Farbe in Zeile/Spalte.
	for (let pass = 0; pass < 2; pass++) {
		for (let a = 0; a < size; a++) {
			let run = 1;
			for (let b = 1; b < size; b++) {
				const cur = pass === 0 ? modules[a][b] : modules[b][a];
				const prev = pass === 0 ? modules[a][b - 1] : modules[b - 1][a];
				if (cur === prev) run++;
				else {
					if (run >= 5) score += 3 + (run - 5);
					run = 1;
				}
			}
			if (run >= 5) score += 3 + (run - 5);
		}
	}

	// Regel 2: 2×2-Blöcke gleicher Farbe.
	for (let y = 0; y < size - 1; y++) {
		for (let x = 0; x < size - 1; x++) {
			const v = modules[y][x];
			if (v === modules[y][x + 1] && v === modules[y + 1][x] && v === modules[y + 1][x + 1]) {
				score += 3;
			}
		}
	}

	// Regel 3: Finder-ähnliche Muster (1:1:3:1:1 mit vier hellen daneben).
	const patterns = [
		[1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0],
		[0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1]
	];
	for (let pass = 0; pass < 2; pass++) {
		for (let a = 0; a < size; a++) {
			for (let b = 0; b + 11 <= size; b++) {
				for (const pat of patterns) {
					let match = true;
					for (let k = 0; k < 11; k++) {
						const v = (pass === 0 ? modules[a][b + k] : modules[b + k][a]) ? 1 : 0;
						if (v !== pat[k]) {
							match = false;
							break;
						}
					}
					if (match) score += 40;
				}
			}
		}
	}

	// Regel 4: Anteil dunkler Module möglichst nahe 50 %.
	let dark = 0;
	for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) if (modules[y][x]) dark++;
	const percent = (dark * 100) / (size * size);
	score += Math.floor(Math.abs(percent - 50) / 5) * 10;

	return score;
}

// ── Öffentliche API ────────────────────────────────────────────────────────

/** Größere Byte-Länge, die encodeQr noch codiert (Version 5, Level M). */
export function maxQrBytes(): number {
	return 84;
}

/**
 * Text als QR-Matrix codieren (Byte-Modus, ECC M, kleinste passende Version
 * 1–5). null = Text zu lang (> 84 Bytes).
 */
export function encodeQr(text: string): QrMatrix | null {
	const bytes = new TextEncoder().encode(text);
	const info = VERSIONS.find((v) => Math.floor((v.dataCodewords * 8 - 12) / 8) >= bytes.length);
	if (!info) return null;

	const codewords = interleaveBlocks(buildDataCodewords(bytes, info), info);
	const { modules, functions } = drawFunctionPatterns(info);

	// Daten in Zickzack platzieren (Spaltenpaare von rechts, Spalte 6 = Timing
	// überspringen, Funktionsmoduln auslassen).
	let bit = 0;
	const size = info.size;
	for (let right = size - 1; right >= 1; right -= 2) {
		if (right === 6) right = 5;
		for (let vert = 0; vert < size; vert++) {
			for (let j = 0; j < 2; j++) {
				const x = right - j;
				const upward = ((right + 1) & 2) === 0;
				const y = upward ? size - 1 - vert : vert;
				if (!functions[y][x] && bit < codewords.length * 8) {
					modules[y][x] = ((codewords[bit >> 3] >>> (7 - (bit & 7))) & 1) === 1;
					bit++;
				}
			}
		}
	}

	// Alle 8 Masken durchprobieren, die mit dem niedrigsten Strafwert gewinnt.
	const base = modules.map((row) => row.slice());
	let bestMask = 0;
	let bestScore = Infinity;
	for (let mask = 0; mask < 8; mask++) {
		for (let y = 0; y < size; y++) modules[y] = base[y].slice();
		applyMask(modules, functions, mask);
		drawFormatBits(modules, size, mask);
		const score = penaltyScore(modules, size);
		if (score < bestScore) {
			bestScore = score;
			bestMask = mask;
		}
	}
	for (let y = 0; y < size; y++) modules[y] = base[y].slice();
	applyMask(modules, functions, bestMask);
	drawFormatBits(modules, size, bestMask);

	return { size, modules, functions };
}