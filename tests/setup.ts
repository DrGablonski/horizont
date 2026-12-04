// Läuft vor jeder Testdatei: Stores schreiben in ein Wegwerf-Verzeichnis,
// nie in ./data des Repos.
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

process.env.DATA_DIR = mkdtempSync(join(tmpdir(), 'horizont-test-'));
