<script lang="ts">
	import { onMount, untrack, type Snippet } from 'svelte';
	import { toast } from 'svelte-sonner';
	import Trash from '@lucide/svelte/icons/trash-2';
	import Clock from '@lucide/svelte/icons/clock';
	import Calendar from '@lucide/svelte/icons/calendar-days';
	import Pin from '@lucide/svelte/icons/map-pin';
	import Notes from '@lucide/svelte/icons/notebook-pen';
	import { api } from '$lib/api';
	import { dayLabel, todayKey } from '$lib/dates';
	import { errMsg } from '$lib/errors';
	import type { CalendarView, EventItem, TaskItem } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import { draft, taskInput, eventInput, rangeLabel } from './entries';
	import TimeFields from './TimeFields.svelte';
	import Sheet from './Sheet.svelte';

	let {
		item,
		calendar,
		slot,
		writable,
		mark,
		originalTask
	}: {
		item: EventItem;
		calendar?: CalendarView;
		slot: string;
		writable: boolean;
		mark: Snippet;
		originalTask?: TaskItem;
	} = $props();
	const app = workspace();
	const original = untrack(() => draft(todayKey(), '', { ...item, ...originalTask }));
	const originalTiming = untrack(() => ({ draft: original, startMs: item.startMs, endMs: item.endMs }));
	let d = $state({ ...original });
	let tile: HTMLElement;
	let title = $state<HTMLInputElement>();
	let times = $state(false);
	let notes = $state(!!original.description);
	let deleting = $state(false);
	let error = $state('');
	let saving = $state(false);
	let pending: Promise<boolean> | undefined;
	const task = $derived(item.kind === 'task');
	const category = $derived(app.categories.find((c) => c.name === d.category));
	const recurrent = $derived(item.kind !== 'task' && item.recurring);
	const due = $derived(d.day ? dayLabel(d.day) + (d.time ? `, ${d.time}` : '') : 'Ohne Fälligkeit');

	function close() {
		if (app.editor?.slot === slot) app.editor = null;
	}
	function save(): Promise<boolean> {
		if (pending) return pending;
		if (deleting) return Promise.resolve(false);
		if (!writable || JSON.stringify(d) === JSON.stringify(original)) {
			close();
			return Promise.resolve(true);
		}
		pending = write().finally(() => {
			pending = undefined;
		});
		return pending;
	}
	async function write() {
		saving = true;
		try {
			if (task) {
				// Die Kalenderansicht verankert erledigte Aufgaben am Erledigungstag.
				// Unbearbeitete Fristen und den Erledigungszeitpunkt deshalb nie überschreiben.
				const patch = taskInput(d);
				if (d.day === original.day && d.time === original.time) delete patch.due;
				delete patch.completed;
				await api.updateTask(item.calendarId, item.uid, patch);
			} else
				await api.updateEvent(item.calendarId, item.uid, {
					...eventInput(d, originalTiming),
					occurrenceMs: recurrent ? item.startMs : undefined
				});
			close();
			app.revision++;
			return true;
		} catch (e) {
			error = errMsg(e);
			if (!tile?.isConnected) toast.error(error);
			return false;
		} finally {
			saving = false;
		}
	}
	async function remove() {
		saving = true;
		const { calendarId, uid } = item;
		try {
			const dueMs = originalTask?.dueMs ?? (item.kind === 'task' ? item.dueMs : undefined);
			if (task) await api.deleteTask(calendarId, uid);
			else await api.deleteEvent(calendarId, uid);
			close();
			app.revision++;
			app.notify(task ? 'Aufgabe gelöscht.' : 'Termin gelöscht.', async () => {
				if (task) {
					const input = taskInput(original);
					if (dueMs != null) input.due = { kind: 'time', ms: dueMs };
					await api.createTask({ ...input, calendarId });
				} else await api.createEvent({ ...eventInput(original, originalTiming), calendarId });
			});
		} catch (e) {
			error = errMsg(e);
		} finally {
			saving = false;
			deleting = false;
		}
	}

	onMount(() => {
		app.editor = { slot, save };
		title?.focus({ preventScroll: true });
		title?.setSelectionRange(d.summary.length, d.summary.length);
		const resize = new ResizeObserver(() => tile?.scrollIntoView({ block: 'nearest' }));
		resize.observe(tile);
		function outside(e: MouseEvent) {
			if (!tile.contains(e.target as Node) && !deleting) void save();
		}
		function key(e: KeyboardEvent) {
			if (deleting || e.isComposing || e.defaultPrevented || document.querySelector('dialog[open]')) return;
			if (e.key === 'Escape') {
				e.stopImmediatePropagation();
				e.preventDefault();
				if (!saving) close();
			} else if (
				e.key === 'Enter' &&
				e.target instanceof HTMLInputElement &&
				e.target.type !== 'checkbox' &&
				tile.contains(e.target)
			) {
				e.preventDefault();
				void save();
			}
		}
		window.addEventListener('keydown', key, true);
		window.addEventListener('click', outside, true);
		return () => {
			resize.disconnect();
			window.removeEventListener('keydown', key, true);
			window.removeEventListener('click', outside, true);
			close();
		};
	});
</script>

<article class="tile" bind:this={tile} aria-label="Eintrag bearbeiten">
	<div class="marker">{@render mark()}</div>
	<fieldset disabled={saving || !writable}>
		{#if writable}
			<input class="title" placeholder="Titel" aria-label="Titel" bind:this={title} bind:value={d.summary}/>
		{:else}<p class="text-[15px]">{item.summary}</p>{/if}
		<div class="row flex-wrap">
			<button class="pill" class:danger={task && d.day && d.day<todayKey() && !d.completed}
				aria-expanded={times} onclick={()=>times=!times}>
				{#if task}<Calendar size={14}/>{due}{:else}<Clock size={14}/>{rangeLabel(d)}{/if}
			</button>
			{#if task}
				<label class="pill">
					{#if d.category}<span class="dot" style:color={category?.color ?? (item.kind==='task'?item.categoryColor:'')}></span>{/if}
					{d.category || 'Kategorie'}
					<select aria-label="Kategorie" bind:value={d.category}>
						<option value="">Ohne Kategorie</option>
						{#if original.category && !app.categories.some(c=>c.name===original.category)}
							<option>{original.category}</option>
						{/if}
						{#each app.categories as c}<option>{c.name}</option>{/each}
					</select>
				</label>
			{/if}
		</div>
		{#if times}
			<div class="times"><TimeFields bind:d {task}/></div>
		{/if}
		{#if !task}
			<label class="row"><Pin size={13} class="sub"/><input class="bare" placeholder="Ort" aria-label="Ort" bind:value={d.location}/></label>
		{/if}
		{#if notes}
			<textarea class="bare w-full resize-y" rows="2" placeholder="Notizen" aria-label="Notizen" bind:value={d.description}></textarea>
		{/if}
		{#if !writable}<p class="sub">Schreibgeschützt</p>
		{:else if recurrent}<p class="sub">Die Änderung gilt nur für dieses Vorkommen.</p>{/if}
		{#if error}<p class="danger" role="alert">{error}</p>{/if}
		<footer class="row dim">
			<span class="dot" style:color={item.calendarColor}></span>
			<span class="truncate flex-1">{[item.calendarName,calendar?.connectionName].filter(Boolean).join(' · ')}</span>
			{#if saving}Speichern …
			{:else if writable}
				{#if !notes}<button class="add-note" title="Notizen hinzufügen" onclick={()=>notes=true}><Notes size={14}/></button>{/if}
				{#if !recurrent}<button title="Löschen …" onclick={()=>deleting=true}><Trash size={15}/></button>{/if}
			{/if}
		</footer>
	</fieldset>
</article>

{#if deleting}
	<Sheet title={task?'Aufgabe löschen?':'Termin löschen?'} accept="Löschen" danger busy={saving}
		cancel={()=>deleting=false} submit={remove} {error}>„{item.summary}“ aus dem Kalender löschen?</Sheet>
{/if}

<style>
	.tile {
		margin: 0 -10px 16px;
		padding: 0 12px 8px 6px;
		background: var(--popover);
		box-shadow: 0 6px 20px #0002;
		border-radius: 12px;
		border: 1px solid var(--input);
		display: flex;
		gap: 6px;
		scroll-margin-block: 16px;
	}
	.marker {
		width: 24px;
		height: 36px;
		display: grid;
		place-items: center;
		flex: none;
	}
	fieldset {
		flex: 1;
		min-width: 0;
		display: flex;
		flex-direction: column;
		gap: 8px;
		padding-top: 8px;
	}
	.tile .title:focus {
		outline: none;
	}
	.title {
		width: 100%;
		font-size: 15px;
		line-height: 18px;
		padding-bottom: 5px;
		border-bottom: 1px solid var(--primary);
		outline: none;
	}
	.pill {
		position: relative;
		border-radius: 13px;
		padding: 5px 10px;
		min-height: 26px;
		background: var(--muted);
		display: flex;
		align-items: center;
		gap: 4px;
		text-align: left;
		max-width: 100%;
		overflow-wrap: anywhere;
	}
	.pill:focus-within {
		outline: 1px solid var(--primary);
	}
	select {
		position: absolute;
		inset: 0;
		opacity: 0;
		width: 100%;
	}
	.times {
		display: grid;
		gap: 8px;
	}
	.times :global(.form-row) {
		display: flex;
		flex-wrap: wrap;
		gap: 4px;
	}
	.times :global(.row) {
		flex-wrap: wrap;
	}
	footer {
		font-size: 11px;
		min-height: 28px;
		gap: 4px;
	}
	footer button {
		padding: 4px;
	}
	footer button:hover {
		color: var(--primary);
	}
	.add-note {
		opacity: 0;
	}
	.tile:hover .add-note,
	.add-note:focus-visible {
		opacity: 1;
	}
</style>
