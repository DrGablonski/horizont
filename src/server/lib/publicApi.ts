// Einzige Quelle der Wahrheit für /api-Endpunkte ohne Login.
// hooks.server.ts lässt genau diese Pfad/Methoden-Paare ohne Session/Token
// durch; tests/arch/apiAuth.test.ts prüft, dass alle anderen Handler über
// withUser() laufen. Wer hier etwas ergänzt, öffnet einen Endpunkt für alle.

export const PUBLIC_API = {
	'/api/auth/login': 'POST',
	'/api/auth/setup': 'POST',
	// Docker-Healthcheck.
	'/api/health': 'GET',
	// „Fehler melden“ muss auch am Login-Screen gehen (Login-Bug sonst nicht meldbar).
	'/api/feedback': 'POST'
} as const satisfies Record<string, 'GET' | 'POST'>;

export function isPublicApi(path: string, method: string): boolean {
	return (PUBLIC_API as Record<string, string>)[path] === method;
}
