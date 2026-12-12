<script lang="ts">
	// Geführte Ersteinrichtung der Headless-Instanz: Konto, Server-Adresse für
	// Geräte (statt localhost) inkl. QR-Code, CalDAV-Verbindung (mit Test) und
	// API-Token. Der Verbindungs- und Token-Abschnitt bleiben auch danach als
	// Verwaltung verfügbar.
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import { toast } from 'svelte-sonner';
	import { api } from '$lib/api';
	import { errMsg } from '$lib/errors';
	import type { ApiTokenView, ConnectionsResponse, ServerInfoResponse } from '$lib/types';
	import Separator from '$lib/components/ui/separator/separator.svelte';
	import Button from '$lib/components/ui/button/button.svelte';
	import QrCode from '$lib/components/QrCode.svelte';
	import ApiTokenSection from '$lib/components/settings/ApiTokenSection.svelte';
	import ConnectionsSection from '$lib/components/settings/ConnectionsSection.svelte';
	import CheckCircleIcon from '@lucide/svelte/icons/circle-check';
	import CopyIcon from '@lucide/svelte/icons/copy';

	let loading = $state(true);
	let username = $state<string | null>(null);
	let info = $state<ServerInfoResponse | null>(null);
	let connections = $state<ConnectionsResponse | null>(null);
	let token = $state<ApiTokenView | null>(null);

	onMount(async () => {
		try {
			const [me, si, conns, tok] = await Promise.all([
				api.me(),
				api.serverInfo(),
				api.connections(),
				api.apiToken()
			]);
			username = me.username;
			info = si;
			connections = conns;
			token = tok;
		} catch (e) {
			toast.error(errMsg(e));
		} finally {
			loading = false;
		}
	});

	// ── Fortschritt der Einrichtung ─────────────────────────────────────────
	const calendarDone = $derived(Boolean(connections && connections.connections.length > 0));
	const tokenDone = $derived(Boolean(token?.hasToken));
	const stepsDone = $derived((username ? 1 : 0) + (calendarDone ? 1 : 0) + (tokenDone ? 1 : 0));
	const allDone = $derived(stepsDone === 3);

	// ── Server-Adresse für Geräte ───────────────────────────────────────────
	// Loopback-Adresse (localhost) nützt anderen Geräten nichts → erste
	// Geräte-Adresse bevorzugen; sonst ist die angerufene Origin richtig.
	const deviceAddress = $derived(
		info
			? info.isLoopback
				? (info.addresses[0] ?? info.origin)
				: info.origin
			: page.url.origin
	);
	const otherAddresses = $derived(
		(info?.addresses ?? []).filter((a) => a !== deviceAddress && a !== info?.origin)
	);
	// Docker im Bridge-Modus sieht die LAN-IP des Hosts nicht (172.x) oder der
	// Server läuft nur auf localhost → Hinweis auf HORIZONT_SERVER_URL zeigen.
	const needsServerUrlHint = $derived(
		Boolean(info?.isLoopback) || deviceAddress.includes('://172.')
	);

	async function copyAddress(): Promise<void> {
		// Die Zwischenablage-API gibt es nur in sicheren Kontexten (HTTPS/localhost) –
		// über http://<LAN-IP> fehlt sie, dann bleibt nur Markieren und Kopieren.
		try {
			if (!navigator.clipboard) throw new Error('keine Zwischenablage');
			await navigator.clipboard.writeText(deviceAddress);
			toast.success('Server-Adresse kopiert.');
		} catch {
			toast.error('Kopieren nicht möglich (nur über HTTPS) – bitte Adresse markieren.');
		}
	}
</script>

<svelte:head>
	<title>Ersteinrichtung · Horizont</title>
</svelte:head>

<div class="max-w-3xl space-y-6">
	<div>
		<h1 class="text-xl font-semibold tracking-tight">Ersteinrichtung</h1>
		<p class="text-sm text-muted-foreground">
			Diese Instanz läuft ohne Kalender-Oberfläche (headless). Termine und
			Workflows nutzt du über die Mac-, iPad- oder iPhone-App oder über den
			MCP-Server. Erledige die drei Schritte unten — die Seite bleibt danach als
			Verwaltung für Verbindungen und API-Token verfügbar.
		</p>
	</div>

	{#if loading}
		<div class="rounded-xl border border-dashed border-border p-8 text-sm text-muted-foreground">
			Wird geladen …
		</div>
	{:else}
		{#if allDone}
			<div class="flex items-center gap-3 rounded-xl border border-green-600/40 bg-green-50 p-4 text-sm text-green-900 dark:bg-green-950/30 dark:text-green-100">
				<CheckCircleIcon class="size-5 shrink-0" />
				<span>
					Einrichtung abgeschlossen — {stepsDone} von 3 Schritten erledigt.
					Verbindungen und API-Token verwaltest du weiterhin auf dieser Seite.
				</span>
			</div>
		{/if}

		<!-- Server-Adresse für Geräte (Apps/MCP) statt localhost -->
		<div class="rounded-xl border border-border bg-card p-5">
			<p class="text-sm font-medium">Server-Adresse für Apps und MCP</p>
			<p class="mt-1 text-sm text-muted-foreground">
				In den Apple-Apps und im MCP-Server (<code>HORIZONT_URL</code>) diese
				Adresse eintragen — am Handy einscannen oder kopieren:
			</p>
			<div class="mt-3 flex flex-col gap-4 sm:flex-row sm:items-center">
				<div class="min-w-0 flex-1 space-y-2">
					<div class="flex items-center gap-2">
						<code class="min-w-0 flex-1 truncate rounded-md bg-muted px-3 py-2 text-sm select-all">
							{deviceAddress}
						</code>
						<Button size="sm" variant="outline" onclick={copyAddress}>
							<CopyIcon class="size-4" />
							Kopieren
						</Button>
					</div>
					{#if otherAddresses.length > 0}
						<p class="text-xs text-muted-foreground">
							Weitere Kandidaten: {otherAddresses.join(', ')}
						</p>
					{/if}
					{#if needsServerUrlHint}
						<p class="text-xs text-muted-foreground">
							Adresse für deine Geräte falsch (z. B. Docker im Bridge-Modus)?
							Setze <code>HORIZONT_SERVER_URL=http://&lt;Host-IP&gt;:8917</code> in der
							docker-compose.yml des Horizont-Verzeichnisses und starte den Container neu.
						</p>
					{/if}
				</div>
				<QrCode value={deviceAddress} size={140} />
			</div>
		</div>

		<!-- Geführte Schritte -->
		<ol class="space-y-3">
			<li class="flex items-start gap-3 rounded-xl border border-border bg-card p-4">
				{#if username}
					<CheckCircleIcon class="mt-0.5 size-5 shrink-0 text-green-600 dark:text-green-400" />
				{:else}
					<span class="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full border border-border text-xs">1</span>
				{/if}
				<div class="min-w-0">
					<p class="text-sm font-medium">Konto {username ? `(${username})` : ''}</p>
					<p class="text-sm text-muted-foreground">
						Du bist angemeldet — das Konto ist angelegt.
					</p>
				</div>
			</li>
			<li class="flex items-start gap-3 rounded-xl border border-border bg-card p-4">
				{#if calendarDone}
					<CheckCircleIcon class="mt-0.5 size-5 shrink-0 text-green-600 dark:text-green-400" />
				{:else}
					<span class="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full border border-border text-xs">2</span>
				{/if}
				<div class="min-w-0">
					<p class="text-sm font-medium">Kalender verbinden</p>
					<p class="text-sm text-muted-foreground">
						CalDAV-URL + Benutzername/Passwort unten eintragen und direkt dort mit
						„Verbindung testen" prüfen.
					</p>
				</div>
			</li>
			<li class="flex items-start gap-3 rounded-xl border border-border bg-card p-4">
				{#if tokenDone}
					<CheckCircleIcon class="mt-0.5 size-5 shrink-0 text-green-600 dark:text-green-400" />
				{:else}
					<span class="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full border border-border text-xs">3</span>
				{/if}
				<div class="min-w-0">
					<p class="text-sm font-medium">API-Token erzeugen</p>
					<p class="text-sm text-muted-foreground">
						Für MCP-Server und Skripte unten ein Token erzeugen
						(<code>HORIZONT_TOKEN</code>).
					</p>
				</div>
			</li>
		</ol>
	{/if}

	<!-- Der Verbindungs-Abschnitt blendet die übrigen Abschnitte erst nach dem Laden der Verbindungen ein. -->
	<ConnectionsSection>
		<Separator />
		<ApiTokenSection />
	</ConnectionsSection>
</div>