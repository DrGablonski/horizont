<script lang="ts">
	import { goto } from '$app/navigation';
	import { api } from '$lib/api';
	import { dayKey } from '$lib/dates';
	import { errMsg } from '$lib/errors';
	import type { SearchResponse, EventItem } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import { dateText } from './entries';
	import Heading from './Heading.svelte';
	import Entry from './Entry.svelte';
	import List from '@lucide/svelte/icons/list-checks';
	import Right from '@lucide/svelte/icons/chevron-right';

	let { term }: { term: string } = $props();
	const app = workspace();
	let response = $state.raw<SearchResponse>();
	let loaded = $state('');
	$effect(() => {
		void app.revision;
		const q = term;
		if (q.length < 2 || q.length > 200) return;
		let current = true;
		const timer = setTimeout(async () => {
			try {
				const result = await api.search(q);
				if (current) response = result;
			} catch (e) {
				if (current) response = { events: [], workflows: [], error: errMsg(e) };
			}
			if (current) loaded = q;
		}, 300);
		return () => {
			current = false;
			clearTimeout(timer);
		};
	});
	const events = $derived(response?.events.filter(app.visible) ?? []);
	const groups = $derived([
		{ title: 'Kommend', items: events.filter((e) => e.kind !== 'task' && e.endMs >= app.now) },
		{ title: 'Vergangen', items: events.filter((e) => e.kind !== 'task' && e.endMs < app.now) },
		{ title: 'Aufgaben', items: events.filter((e) => e.kind === 'task') }
	]);
	function date(item: EventItem) {
		if (item.kind !== 'task') return dateText(dayKey(item.startMs));
		const day = item.dueMs != null ? dayKey(item.dueMs) : item.dueKey;
		return day ? `Fällig am ${dateText(day)}` : 'Ohne Fälligkeit';
	}
</script>

<main class="page">
	<Heading title="Suche."/>
	<div class="scroll fade-list max-w-[792px] space-y-4">
		{#if term.length<2}Gib mindestens zwei Zeichen ein.
		{:else if term.length>200}Der Suchbegriff darf höchstens 200 Zeichen lang sein.
		{:else if loaded!==term || !response}Suche läuft …
		{:else}
			{#if response.error}<p class="status">{response.error} <button onclick={()=>app.revision++}>Erneut versuchen</button></p>{/if}
			{#if response.truncated}<p>Die Suche zeigt höchstens 200 Einträge. Grenze den Suchbegriff weiter ein.</p>{/if}
			{#if !events.length && !response.workflows.length && !response.error}Keine sichtbaren Treffer für „{term}“.{/if}
			{#each groups as group (group.title)}
				{#if group.items.length}
					<section>
						<h2 class="section-name sub">{group.title}</h2>
						{#each group.items as item (item.id)}
							<Entry {item} day="suche" subtitle={date(item)}/>
						{/each}
					</section>
				{/if}
			{/each}
			{#if response.workflows.length}
				<section>
					<h2 class="section-name sub">Workflows</h2>
					{#each response.workflows as workflow (workflow.id)}
						<button class="row hover-row h-9 w-full rounded-lg text-[15px]" onclick={()=>{
							app.workflow=workflow.id; void goto('/?ansicht=workflows');
						}}><List size={17}/>{workflow.title}<Right size={14} class="ml-auto"/></button>
					{/each}
				</section>
			{/if}
			<p class="dim text-xs">Termine von einem Jahr zurück bis ein Jahr voraus. Aufgaben und Workflows ohne Zeitgrenze.</p>
		{/if}
	</div>
</main>
