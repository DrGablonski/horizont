<script lang="ts">
	import Check from '@lucide/svelte/icons/check';
	import { onDestroy } from 'svelte';
	import { toast } from 'svelte-sonner';
	import { api } from '$lib/api';
	import { dayKey, dayLabel, timeShort, todayKey } from '$lib/dates';
	import { errMsg } from '$lib/errors';
	import type { EventItem, TaskItem } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import EntryTile from './EntryTile.svelte';

	let { item, day, subtitle = '' }: { item: EventItem; day: string; subtitle?: string } = $props();
	const app = workspace();
	const slot = $derived(`${day}.${item.id}`);
	const task = $derived(item.kind === 'task' ? item : undefined);
	const calendar = $derived(app.calendars.find((c) => c.id === item.calendarId));
	const writable = $derived(!!calendar?.writable && !calendar.writeDisabled);
	const late = $derived(task?.overdue && !task.completed);
	const ended = $derived(!task && day === todayKey() && !item.allDay && item.endMs < app.now);
	const time = $derived(
		!task
			? item.allDay
				? 'ganztägig'
				: timeShort(item.startMs)
			: late
				? `seit ${dayLabel(task.dueKey || dayKey(task.dueMs ?? task.startMs))}`
				: task.dueMs != null
					? timeShort(task.dueMs)
					: ''
	);
	let busy = $state(false);
	let opening = $state(false);
	let originalTask = $state.raw<TaskItem>();
	let optimistic = $state<boolean>();
	let mounted = true;
	onDestroy(() => {
		mounted = false;
	});
	const completed = $derived(optimistic ?? task?.completed);
	$effect(() => {
		void item;
		optimistic = undefined;
	});
	async function toggle() {
		if (!task || busy || opening || !writable) return;
		const { calendarId, uid, completed: was } = task;
		busy = true;
		try {
			if (!(await app.finish())) return;
			optimistic = !was;
			await api.updateTask(calendarId, uid, { completed: !was });
			app.revision++;
			app.notify(was ? 'Aufgabe wieder geöffnet.' : 'Aufgabe erledigt.', async () => {
				await api.updateTask(calendarId, uid, { completed: was });
				optimistic = undefined;
			});
		} catch (e) {
			optimistic = undefined;
			toast.error(errMsg(e));
		} finally {
			busy = false;
		}
	}
	async function open() {
		if (busy || opening) return;
		opening = true;
		try {
			if (!(await app.finish())) return;
			if (task?.completed && day !== 'suche' && writable) {
				// Im Monatsraster steht die Aufgabe am Erledigungstag. Für die
				// Kachel und die Rücknahme brauchen wir ihre tatsächliche Fälligkeit.
				const { tasks } = await api.tasks();
				if (!(await app.finish())) return;
				originalTask = tasks.find((t) => t.calendarId === task.calendarId && t.uid === task.uid);
				if (!originalTask) throw new Error('Diese Aufgabe ist nicht mehr verfügbar.');
			}
			if (mounted) app.editor = { slot, save: async () => true };
		} catch (e) {
			toast.error(errMsg(e));
		} finally {
			opening = false;
		}
	}
</script>

{#snippet mark()}
	{#if task}
		<button class="tick" disabled={busy || !writable} aria-pressed={!!completed}
			aria-label={(completed?'Wieder öffnen: ':'Erledigen: ')+item.summary} onclick={toggle}>
			{#if completed}<Check size={12}/>{/if}
		</button>
	{:else}
		<span class="dot" style:color={item.calendarColor}></span>
	{/if}
{/snippet}

{#if app.editor?.slot===slot}
	<EntryTile {item} {slot} {calendar} {writable} {mark} {originalTask}/>
{:else}
	<div class="entry hover-row" title={[item.calendarName,item.kind==='task'?item.category:item.location,!writable?'Schreibgeschützt':''].filter(Boolean).join(' · ')}>
		<div class="marker">{@render mark()}</div>
		<button class="details" disabled={opening} onclick={open}>
			<span class="min-w-0">
				<span class="summary" class:dim={completed || ended} class:line-through={completed}>{item.summary}</span>
				{#if subtitle}<small class="sub">{subtitle}</small>{/if}
			</span>
			{#if time}<span class="time" class:danger={late} class:dim={ended}>{time}</span>{/if}
		</button>
	</div>
{/if}

<style>
	.entry {
		display: flex;
		margin-left: -4px;
		padding-right: 6px;
		border-radius: 8px;
		align-items: flex-start;
		gap: 6px;
	}
	.marker {
		height: 36px;
		width: 24px;
		flex: none;
		display: grid;
		place-items: center;
	}
	.details {
		text-align: left;
		flex: 1;
		min-width: 0;
		display: flex;
		align-items: baseline;
		gap: 8px;
		justify-content: space-between;
		padding: 9px 0;
		font-size: 15px;
		line-height: 18px;
	}
	.summary {
		overflow-wrap: anywhere;
		display: -webkit-box;
		line-clamp: 2;
		-webkit-line-clamp: 2;
		-webkit-box-orient: vertical;
		overflow: hidden;
	}
	.time {
		font-size: 14px;
		color: var(--sub);
		font-variant-numeric: tabular-nums;
		white-space: nowrap;
	}
	small {
		display: block;
		font-size: 11px;
	}
</style>
