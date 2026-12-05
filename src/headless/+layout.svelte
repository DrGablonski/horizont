<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { onMount } from 'svelte';
	import type { Snippet } from 'svelte';
	import '../app.css';
	import { applyTheme, getStoredTheme } from '$lib/theme';
	import ThemeToggle from '$lib/components/ThemeToggle.svelte';
	import { Toaster } from '$lib/components/ui/sonner';
	import Button from '$lib/components/ui/button/button.svelte';
	import Badge from '$lib/components/ui/badge/badge.svelte';
	import { api } from '$lib/api';
	import type { AppUser } from '$lib/types';
	import HorizontMark from '$lib/components/HorizontMark.svelte';
	import LogOutIcon from '@lucide/svelte/icons/log-out';
	import Spinner from '$lib/components/ui/spinner/spinner.svelte';

	let { children }: { children: Snippet } = $props();

	// Wie im Web-Layout: der Server-Hook leitet unangemeldete Requests von
	// App-Seiten nach /login bzw. /setup weiter; dort bleibt `user` null.
	let user = $state<AppUser | null>(null);

	// Session-Status holen – reaktiv auf Navigation, damit auch nach einer
	// Client-Side-Auth (Login/Setup) Header korrekt gerendert wird.
	let meRequest = 0;
	$effect(() => {
		const p = page.url.pathname;
		if (p === '/login' || p === '/setup') return;
		if (user) return;
		const id = ++meRequest;
		api
			.me()
			.then((u) => {
				if (id === meRequest) user = u;
			})
			.catch(() => {});
	});
	const loggedIn = $derived(user !== null);

	let loggingOut = $state(false);
	async function logout(): Promise<void> {
		loggingOut = true;
		try {
			await api.logout();
		} catch {
			/* Session ist eh in-memory; Redirect trotzdem. */
		}
		user = null;
		await goto('/login', { invalidateAll: true });
	}

	onMount(() => {
		applyTheme(getStoredTheme());
		const mq = window.matchMedia('(prefers-color-scheme: dark)');
		const onChange = () => applyTheme(getStoredTheme());
		mq.addEventListener('change', onChange);
		return () => mq.removeEventListener('change', onChange);
	});
</script>

<div class="flex min-h-screen flex-col bg-background text-foreground">
	<header class="sticky top-0 z-40 border-b border-border bg-background/80 backdrop-blur">
		<div class="mx-auto flex h-14 w-full max-w-3xl items-center gap-2.5 px-4">
			<HorizontMark size={36} class="shrink-0" />
			<span class="text-lg font-semibold tracking-tight">Horizont</span>
			<Badge variant="secondary">Server</Badge>

			<div class="ml-auto flex items-center gap-2">
				<ThemeToggle />
				{#if loggedIn}
					<div class="mx-1 h-6 w-px bg-border"></div>
					<span class="max-w-40 truncate text-sm text-muted-foreground">{user?.username}</span>
					<Button variant="ghost" size="icon" title="Abmelden" disabled={loggingOut} onclick={logout}>
						{#if loggingOut}
							<Spinner class="size-4" />
						{:else}
							<LogOutIcon class="size-4" />
						{/if}
					</Button>
				{/if}
			</div>
		</div>
	</header>

	<main class="mx-auto w-full max-w-3xl flex-1 px-4 py-6">
		{@render children()}
	</main>
</div>

<Toaster richColors position="top-right" />