<script lang="ts">
	import { page } from '$app/state';
	import { goto, afterNavigate, beforeNavigate, onNavigate } from '$app/navigation';
	import { onMount, tick, untrack, type Snippet } from 'svelte';
	import Filter from '@lucide/svelte/icons/list-filter';
	import Search from '@lucide/svelte/icons/search';
	import Settings from '@lucide/svelte/icons/settings';
	import X from '@lucide/svelte/icons/x';
	import Refresh from '@lucide/svelte/icons/refresh-cw';
	import { Toaster } from '$lib/components/ui/sonner';
	import { isValidMonthKey } from '$lib/dates';
	import type { AppUser } from '$lib/types';
	import { Workspace, provideWorkspace } from './workspace.svelte';
	import Landscape from './Landscape.svelte';
	import Home from './Home.svelte';
	import Calendar from './Calendar.svelte';
	import Workflows from './Workflows.svelte';
	import Results from './Results.svelte';
	import Preferences from './Preferences.svelte';
	import './desktop.css';

	let { user, logout, children }: { user: AppUser | null; logout: () => Promise<void>; children: Snippet } =
		$props();
	const app = new Workspace();
	provideWorkspace(app);
	const path = $derived(page.url.pathname);
	const auth = $derived(path === '/login' || path === '/setup');
	const tabs = [
		['Horizont', '/'],
		['Kalender', '/archiv'],
		['Workflows', '/?ansicht=workflows']
	];
	const section = $derived(
		path === '/archiv'
			? 1
			: path.startsWith('/fokus/') || page.url.searchParams.get('ansicht') === 'workflows'
				? 2
				: 0
	);
	let query = $state('');
	let search = $state<HTMLInputElement>();
	let showSearch = $state(false);
	let filter = $state<HTMLDivElement>();
	let filtering = $state(false);
	const available = $derived(app.calendars.filter((c) => !c.hidden));
	let previous = $state('/');

	beforeNavigate(({ type, to, cancel }) => {
		if (type !== 'link' || !app.editor || !to?.route.id) return;
		cancel();
		void navigate(to.url);
	});

	// Auch beim Zurückblättern im Browser und bei programmatischer Navigation speichern.
	onNavigate(async () => {
		if (!(await app.finish())) app.reportUnsaved();
	});

	afterNavigate(({ from, to }) => {
		closeSearch();
		filtering = false;
		if (to?.url?.pathname === '/einstellungen' && from?.url) previous = from.url.pathname + from.url.search;
		if (from?.url?.pathname === '/einstellungen' && !auth) void app.refresh(false);
		const month = to?.url?.searchParams.get('monat') ?? null;
		if (path === '/archiv' && isValidMonthKey(month) && !app.day.startsWith(month)) app.day = `${month}-01`;
	});

	$effect(() => {
		if (!auth) untrack(() => void app.refresh(false));
	});

	$effect(() => {
		if (user) app.reminders.load(user.id);
	});

	onMount(() => {
		const timer = setInterval(() => {
			const yesterday = new Date(app.now).toDateString();
			app.now = Date.now();
			if (user && !auth) void app.reminders.check().catch(() => {});
			if (!auth && yesterday !== new Date().toDateString()) void app.refresh();
		}, 60000);
		return () => clearInterval(timer);
	});

	async function openSearch() {
		if (!(await app.finish())) return;
		showSearch = true;
		await tick();
		search?.focus();
	}
	function closeSearch() {
		showSearch = false;
		query = '';
	}
	async function navigate(url: URL | string, reset = false) {
		if (!(await app.finish())) return;
		if (reset) {
			closeSearch();
			if (url === '/') app.period = 1;
		}
		await goto(url);
	}
	function selectTab(event: MouseEvent, href: string) {
		if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
		event.preventDefault();
		void navigate(href, true);
	}
	async function filterCalendar(input: HTMLInputElement, id: string) {
		const checked = input.checked;
		if (!(await app.finish())) {
			input.checked = !app.hidden.includes(id);
			return;
		}
		app.hidden = checked ? app.hidden.filter((value) => value !== id) : [...new Set([...app.hidden, id])];
	}
	function keys(e: KeyboardEvent) {
		if (auth || e.defaultPrevented || document.querySelector('dialog[open], .fixed.inset-0.z-50')) return;
		if (e.key === 'Escape') {
			if (app.editor) return;
			if (filtering) filtering = false;
			else if (showSearch) closeSearch();
			else if (path === '/einstellungen') void goto(previous);
			else if (section === 0) app.period = 1;
			return;
		}
		if (!(e.ctrlKey || e.metaKey) || path === '/einstellungen') return;
		if (e.key === 'f') void openSearch();
		else if (e.key === ',') void navigate('/einstellungen');
		else if (e.key === 'r') void app.refresh();
		else if (['1', '2', '3'].includes(e.key)) void navigate(tabs[Number(e.key) - 1][1], true);
		else return;
		e.preventDefault();
	}
</script>

<svelte:head>
	{#if !auth && path !== '/einstellungen'}
		<title>{query.trim() ? 'Suche · Horizont' : section === 0 ? 'Horizont' : `${tabs[section][0]} · Horizont`}</title>
	{/if}
</svelte:head>

<svelte:window onkeydown={keys} onpointerdown={e => {
	if (!filter?.contains(e.target as Node)) filtering=false;
}}/>

<div class="hz">
	{#if auth}
		{@render children()}
	{:else if path === '/einstellungen'}
		<Preferences {user} {logout} {previous}/>
	{:else}
		<div class="surface">
			<Landscape/>
			<header>
				<nav aria-label="Hauptnavigation">
					{#each tabs as [label, href], i}
					<a {href} aria-current={section===i && !query.trim() ? 'page' : undefined}
						onclick={event=>selectTab(event,href)}>{label}</a>
					{/each}
				</nav>
				<div class="actions">
					{#if section!==2 || query.trim()}
						<div class="relative" bind:this={filter}>
							<button class="tool" aria-label="Kalender filtern" title="Kalender in diesem Fenster filtern"
								aria-expanded={filtering} onclick={()=>filtering=!filtering}>
								<Filter size={17}/>
								{#if app.hidden.length}<span class="accent">{available.length-app.hidden.length}/{available.length}</span>{/if}
							</button>
							{#if filtering}
								<div class="popover right-0 min-w-56">
									<p class="dim px-2 py-1">Nur in diesem Fenster</p>
									{#each available as c (c.id)}
										<label class="menu-action cursor-pointer">
											<input type="checkbox" checked={!app.hidden.includes(c.id)}
												onchange={e=>void filterCalendar(e.currentTarget,c.id)}/>
											<span class="dot" style:color={c.color}></span>{[c.name,c.connectionName].filter(Boolean).join(' · ')}
										</label>
									{/each}
									<hr class="my-1"/>
									<button class="menu-action" disabled={!app.hidden.length} onclick={()=>app.hidden=[]}>Alle anzeigen</button>
									<button class="menu-action" onclick={()=>{filtering=false; void app.refresh()}}><Refresh size={14}/>Aktualisieren</button>
								</div>
							{/if}
						</div>
					{/if}
					{#if showSearch}
						<div class="search row">
							<Search size={14}/>
							<input class="bare" aria-label="Suchen" placeholder="Suchen" bind:this={search} bind:value={query}
								onblur={()=> {if (!query.trim()) showSearch=false}}/>
							<button aria-label="Suche schließen" onclick={closeSearch}><X size={14}/></button>
						</div>
					{:else}
						<button class="tool" aria-label="Suchen" title="Suchen (⌘F)" onclick={openSearch}><Search size={16}/></button>
					{/if}
					<a class="tool" href="/einstellungen" aria-label="Einstellungen" title="Einstellungen (⌘,)"><Settings size={17}/></a>
				</div>
			</header>
			{#if query.trim()}
				<Results term={query.trim()}/>
			{:else if path.startsWith('/fokus/')}
				<main class="page"><div class="scroll pb-8">{@render children()}</div></main>
			{:else if section===1}
				<Calendar/>
			{:else if section===2}
				<Workflows/>
			{:else if path==='/'}
				<Home/>
			{:else}
				{@render children()}
			{/if}
		</div>
	{/if}
	<Toaster position="bottom-center" offset="84px" closeButton/>
</div>

<style>
	header,
	nav,
	.actions {
		display: flex;
		align-items: center;
		gap: 4px;
	}
	header {
		position: relative;
		height: 52px;
		justify-content: center;
		z-index: 20;
		color: var(--sub);
	}
	nav a {
		font-size: 14px;
		padding: 6px 12px;
		border-radius: 8px;
	}
	nav a:hover {
		background: var(--muted);
	}
	.actions {
		position: absolute;
		right: 22px;
	}
	.search {
		width: clamp(152px, calc(50vw - 290px), 200px);
		height: 29px;
		padding: 0 10px;
		border-radius: 15px;
		border: 1px solid var(--border);
		background: var(--muted);
	}
	.search:focus-within {
		border-color: var(--primary);
	}
</style>
