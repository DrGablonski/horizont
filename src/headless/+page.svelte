<script lang="ts">
	import { page } from '$app/state';
	import { toast } from 'svelte-sonner';
	import Separator from '$lib/components/ui/separator/separator.svelte';
	import Button from '$lib/components/ui/button/button.svelte';
	import ApiTokenSection from '$lib/components/settings/ApiTokenSection.svelte';
	import ConnectionsSection from '$lib/components/settings/ConnectionsSection.svelte';
	import CopyIcon from '@lucide/svelte/icons/copy';

	const serverAddress = $derived(page.url.origin);

	// Die Zwischenablage-API gibt es nur in sicheren Kontexten (HTTPS/localhost) –
	// über http://<LAN-IP> fehlt sie, dann bleibt nur Markieren und Kopieren.
	async function copyAddress(): Promise<void> {
		try {
			if (!navigator.clipboard) throw new Error('keine Zwischenablage');
			await navigator.clipboard.writeText(serverAddress);
			toast.success('Server-Adresse kopiert.');
		} catch {
			toast.error('Kopieren nicht möglich (nur über HTTPS) – bitte Adresse markieren.');
		}
	}
</script>

<svelte:head>
	<title>Server · Horizont</title>
</svelte:head>

<div class="max-w-3xl space-y-6">
	<div>
		<h1 class="text-xl font-semibold tracking-tight">Server-Verwaltung</h1>
		<p class="text-sm text-muted-foreground">
			Diese Instanz läuft ohne Kalender-Oberfläche (headless). Termine und
			Workflows nutzt du über die Mac-, iPad- oder iPhone-App oder über den
			MCP-Server. Hier legst du dein Konto an, verwaltest CalDAV-Verbindungen
			und API-Token.
		</p>
	</div>

	<div class="rounded-xl border border-border bg-card p-5">
		<p class="text-sm font-medium">Server-Adresse für die Apps</p>
		<p class="mt-1 text-sm text-muted-foreground">
			In den Apple-Apps und im MCP-Server diese Adresse eintragen:
		</p>
		<div class="mt-3 flex items-center gap-2">
			<code class="min-w-0 flex-1 truncate rounded-md bg-muted px-3 py-2 text-sm select-all">
				{serverAddress}
			</code>
			<Button size="sm" variant="outline" onclick={copyAddress}>
				<CopyIcon class="size-4" />
				Kopieren
			</Button>
		</div>
	</div>

	<!-- Der Verbindungs-Abschnitt blendet die übrigen Abschnitte erst nach dem Laden der Verbindungen ein. -->
	<ConnectionsSection>
		<Separator />
		<ApiTokenSection />
	</ConnectionsSection>
</div>