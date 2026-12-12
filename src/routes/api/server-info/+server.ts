// GET /api/server-info — Geräte-taugliche Server-Adresse für die
// Headless-Admin-Seite (Apps/MCP laufen auf anderen Geräten, dort nützt
// „localhost" nichts).
//
// Reihenfolge der Kandidaten:
//   1. HORIZONT_SERVER_URL (Umgebung) — fest gesetzte Adresse, z. B. im Docker
//      Bridge-Netz, in dem der Container die LAN-IP des Hosts nicht sieht.
//   2. LAN-IPv4-Adressen des Servers (os.networkInterfaces), sortiert nach
//      Wahrscheinlichkeit (192.168.* vor 10.* vor 172.* vor Rest).
// Der Port der LAN-Adressen kommt vom Host-Header (Docker-Mapping
// 8917:3000 → http://192.168.x.x:8917 ist dann korrekt).

import { json } from '@sveltejs/kit';
import os from 'node:os';
import { withUser } from '$server/lib/route';
import type { ServerInfoResponse } from '$lib/types';

/** Hostnamen, die für andere Geräte nicht erreichbar sind. */
const LOOPBACK_HOSTS = new Set(['localhost', '127.0.0.1', '::1', '[::1]', '0.0.0.0', '0:0:0:0:0:0:0:1']);

/** Host-Header → Hostname ohne Port (IPv6 in eckigen Klammern bleibt stehen). */
function hostnameOf(host: string): string {
	const withoutPort = host.replace(/:\d+$/, '');
	return withoutPort.toLowerCase();
}

/** Port-Suffix (:8917) aus dem Host-Header, sonst '' (Reverse Proxy / Default-Ports). */
function portSuffixOf(host: string): string {
	const m = host.match(/:(\d+)$/);
	return m ? `:${m[1]}` : '';
}

/** LAN-IPv4-Kandidaten, sortiert: 192.168.* → 10.* → 172.* → Rest. */
function lanAddresses(proto: string, portSuffix: string): string[] {
	const ips: string[] = [];
	for (const infos of Object.values(os.networkInterfaces())) {
		for (const info of infos ?? []) {
			if (info.family !== 'IPv4' || info.internal) continue;
			if (info.address.startsWith('169.254.')) continue; // Link-Local
			ips.push(info.address);
		}
	}
	const rank = (ip: string): number => {
		if (ip.startsWith('192.168.')) return 0;
		if (ip.startsWith('10.')) return 1;
		if (/^172\.(1[6-9]|2\d|3[01])\./.test(ip)) return 2; // Docker-Bridge
		return 3;
	};
	ips.sort((a, b) => rank(a) - rank(b) || a.localeCompare(b, undefined, { numeric: true }));
	return ips.map((ip) => `${proto}://${ip}${portSuffix}`);
}

export const GET = withUser(({ url, request }): Response => {
	// Hinter einem Reverse Proxy: x-forwarded-* bevorzugen, sonst Host-Header.
	const forwardedHost = request.headers.get('x-forwarded-host')?.split(',')[0]?.trim();
	const forwardedProto = request.headers.get('x-forwarded-proto')?.split(',')[0]?.trim();
	const host = forwardedHost ?? request.headers.get('host') ?? url.host;
	const proto = forwardedProto ?? url.protocol.replace(':', '') ?? 'http';
	const origin = `${proto}://${host}`;

	const envUrl = process.env.HORIZONT_SERVER_URL?.trim().replace(/\/+$/, '');
	const addresses = envUrl
		? [envUrl]
		: lanAddresses(proto === 'https' ? 'https' : 'http', portSuffixOf(host));

	const result: ServerInfoResponse = {
		origin,
		isLoopback: LOOPBACK_HOSTS.has(hostnameOf(host)),
		addresses
	};
	return json(result);
});