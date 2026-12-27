<script lang="ts">
	import { page } from '$app/state';
	import { untrack } from 'svelte';
	import Settings from '@lucide/svelte/icons/settings';
	import User from '@lucide/svelte/icons/circle-user';
	import Calendar from '@lucide/svelte/icons/calendar';
	import Tag from '@lucide/svelte/icons/tag';
	import Bell from '@lucide/svelte/icons/bell';
	import Workflow from '@lucide/svelte/icons/workflow';
	import CalendarSettings from './CalendarSettings.svelte';
	import X from '@lucide/svelte/icons/x';
	import { applyTheme, getStoredTheme, type Theme } from '$lib/theme';
	import type { AppUser } from '$lib/types';
	import Connections from '$lib/components/settings/ConnectionsSection.svelte';
	import Notify from '$lib/components/settings/NotifySection.svelte';
	import Tokens from '$lib/components/settings/ApiTokenSection.svelte';
	import Categories from '$lib/components/settings/CategoriesSection.svelte';
	import { workspace } from './workspace.svelte';
	import Reminders from './Reminders.svelte';
	import Sheet from './Sheet.svelte';

	let { user, logout, previous }: { user: AppUser | null; logout: () => Promise<void>; previous: string } =
		$props();
	const app = workspace();
	const sections = ['Allgemein', 'Konto', 'Kalenderquellen', 'Kategorien', 'Mitteilungen', 'Integrationen'];
	const icons = [Settings, User, Calendar, Tag, Bell, Workflow];
	const modes = [
		['system', 'Automatisch'],
		['light', 'Hell'],
		['dark', 'Dunkel']
	] as const;
	let theme = $state(getStoredTheme());
	let active = $state(untrack(() => Math.max(0, sections.indexOf(page.url.searchParams.get('bereich') ?? ''))));
	let confirmingLogout = $state(false);
	let leaving = $state(false);

	async function signOut() {
		leaving = true;
		await logout();
		leaving = false;
		confirmingLogout = false;
	}

	let content: HTMLElement;
	function changeTheme(mode: Theme) {
		theme = mode;
		localStorage.setItem('horizont-theme', mode);
		applyTheme(mode);
	}
</script>

<svelte:head><title>Einstellungen · Horizont</title></svelte:head>

<div class="prefs">
	<nav aria-label="Einstellungen">
		{#each sections as section,i}
			{@const Icon=icons[i]}
			<button aria-current={i===active?'page':undefined} onclick={()=>{active=i;content.scrollTop=0}}>
				<Icon size={14}/>{section}
			</button>
		{/each}
	</nav>
	<main bind:this={content} class="scroll">
		<a class="tool absolute right-5 top-5" title="Einstellungen schließen" href={previous}><X size={18}/></a>
		<h1>{sections[active]}</h1>
		<div class="content space-y-5">
			{#if active===0}
				<section>
					<h2>Darstellung</h2>
					<div class="modes">
						{#each modes as [key,label]}
							<button aria-pressed={theme===key} onclick={()=>changeTheme(key)}>{label}</button>
						{/each}
					</div>
				</section>
			{:else if active===1}
				<section><h2>Profil</h2><p>Angemeldet als　{user?.username}</p>
					<button class="small" onclick={()=>confirmingLogout=true}>Abmelden …</button>
				</section>
				<section><h2>Server</h2><p>Aktive Serveradresse　{location.origin}</p></section>
			{:else if active===2}
				<p class="sub">Horizont holt deine Kalender über CalDAV. Der Stern markiert den Standardkalender für neue Einträge.</p>
				<Connections onChanged={()=>void app.refreshSources()}>
					{#snippet calendars(connection,reload)}
						<CalendarSettings {connection} {reload}/>
					{/snippet}
				</Connections>
			{:else if active===3}
				<Categories bind:cats={app.categories} desktop/>
			{:else if active===4}
				<Reminders/>
			{:else}
				<Notify cats={app.categories}/>
				<hr/>
				<Tokens/>
			{/if}
		</div>
	</main>
</div>

{#if confirmingLogout}
	<Sheet title="Von Horizont abmelden?" accept="Abmelden" danger busy={leaving}
		cancel={()=>confirmingLogout=false} submit={signOut}>
		Du kannst dich jederzeit wieder anmelden.
	</Sheet>
{/if}

<style>
	.prefs {
		display: grid;
		grid-template-columns: 184px 1fr;
		height: 100dvh;
	}
	nav {
		background: var(--sidebar);
		padding: 16px 12px;
		border-right: 1px solid var(--border);
	}
	nav button {
		width: 100%;
		padding: 8px 12px;
		display: flex;
		gap: 10px;
		align-items: center;
		margin-bottom: 4px;
		border-radius: 8px;
		color: var(--sub);
		font-size: 12px;
	}
	nav button:hover,
	.small:hover {
		background: var(--muted);
	}
	nav button[aria-current] {
		background: var(--tint);
	}
	nav button[aria-current] :global(svg) {
		color: var(--primary);
	}
	main {
		position: relative;
		padding: 16px 24px;
	}
	h1 {
		margin-bottom: 16px;
	}
	h2 {
		font-size: 14px;
		font-weight: 650;
		margin-bottom: 10px;
	}
	.content {
		max-width: 760px;
	}
	.content :global(.rounded-xl.bg-card) {
		padding: 0;
		border: none;
		background: none;
	}
	.content :global(input[type="color"]) {
		width: 44px;
		height: 22px;
		background: none;
		padding: 0;
		border: none;
		cursor: pointer;
	}
	.content :global(input[type="color"]::-webkit-color-swatch-wrapper) {
		padding: 1px;
	}
	.content :global(input[type="color"]::-webkit-color-swatch) {
		border: 1px solid var(--input);
		border-radius: 15px;
	}
	.modes {
		display: flex;
		background: var(--muted);
		width: 300px;
		border-radius: 7px;
		padding: 2px;
	}
	.modes button,
	.small {
		padding: 4px 10px;
		font-size: 12px;
		border-radius: 5px;
	}
	.small {
		margin: 10px 0;
		background: var(--muted);
	}
	.modes button {
		flex: 1;
	}
	.modes button[aria-pressed="true"] {
		background: var(--input);
	}
</style>
