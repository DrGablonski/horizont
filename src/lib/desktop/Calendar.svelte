<script lang="ts">
	import { replaceState } from '$app/navigation';
	import { page } from '$app/state';
	import CalendarClock from '@lucide/svelte/icons/calendar-clock';
	import { api } from '$lib/api';
	import { dayKey, monthGridDays, shiftDayKey, todayKey } from '$lib/dates';
	import { errMsg } from '$lib/errors';
	import type { ArchiveMonth, EventItem } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import { weekDays, dateText, moveMonth } from './entries';
	import { pager } from './pager';
	import Heading from './Heading.svelte';
	import Entry from './Entry.svelte';
	import Composer from './Composer.svelte';

	const app = workspace();
	const month = $derived(app.day.slice(0, 7));
	const today = $derived(dayKey(app.now));
	const days = $derived(app.weekly ? weekDays(app.day) : monthGridDays(month));
	const first = $derived(days[0]);
	const last = $derived(days[days.length - 1]);
	const shown = $derived(app.weekly ? [...new Set([first.slice(0, 7), last.slice(0, 7)])] : [month]);
	const sameMonth = $derived(shown.length === 1);
	const short = { day: 'numeric', month: 'short' } as const;
	const title = $derived(
		!app.weekly
			? `${dateText(app.day, { month: 'long' })}.`
			: sameMonth
				? `${Number(first.slice(-2))}.–${dateText(last, { day: 'numeric', month: 'long' })}.`
				: `${dateText(first, short)} – ${dateText(last, short)}`.replace(/\.?$/, '.')
	);
	const year = $derived(
		app.weekly && first.slice(0, 4) !== last.slice(0, 4)
			? `${first.slice(0, 4)}/${last.slice(0, 4)}`
			: month.slice(0, 4)
	);

	let height = $state(0);
	const lines = $derived(Math.max(0, Math.floor((height / (days.length / 7) - 40) / 15)));
	let months = $state.raw<Record<string, ArchiveMonth>>({});
	let error = $state('');
	let loading = $state(false);
	let jump: HTMLInputElement;
	const entries = $derived.by(() => {
		const map = new Map<string, EventItem[]>();
		for (const key of shown)
			for (const day of months[key]?.days ?? []) {
				if (day.dayKey.startsWith(key)) map.set(day.dayKey, day.events.filter(app.visible));
			}
		return map;
	});
	const requested = $derived(shown.join(','));
	$effect(() => {
		void app.revision;
		const keys = requested.split(',');
		let current = true;
		loading = true;
		error = '';
		Promise.all(keys.map(api.calendarMonth))
			.then((result) => {
				if (!current) return;
				months = { ...months, ...Object.fromEntries(result.map((m) => [m.monthKey, m])) };
				error = result.find((m) => m.error)?.error ?? '';
			})
			.catch((e) => {
				if (current) error = errMsg(e);
			})
			.finally(() => {
				if (current) loading = false;
			});
		return () => {
			current = false;
		};
	});

	function selectDay(day: string) {
		app.day = day;
		const url = new URL(page.url);
		url.searchParams.set('monat', day.slice(0, 7));
		replaceState(url, page.state);
	}

	async function showDay(day: string) {
		if (await app.finish()) selectDay(day);
	}

	async function setWeekly(weekly: boolean) {
		if (await app.finish()) app.weekly = weekly;
	}

	const { attach, turn } = pager(
		app,
		() => true,
		(step) => {
			selectDay(app.weekly ? shiftDayKey(app.day, step * 7) : moveMonth(app.day, step));
		}
	);
</script>

<main class="page" use:attach>
	<Heading {title} accent={year} {turn}
		prev={app.weekly?'Vorherige Woche':'Vorheriger Monat'} next={app.weekly?'Nächste Woche':'Nächster Monat'}>
		{#if app.weekly ? !days.includes(today) : !today.startsWith(month)}
			<button class="tool" onclick={()=>showDay(todayKey())}>Heute</button>
		{/if}
		<div>
			<button class="tool" aria-pressed={app.weekly} onclick={()=>setWeekly(true)}>Woche</button>
			<button class="tool" aria-pressed={!app.weekly} onclick={()=>setWeekly(false)}>Monat</button>
		</div>
		<div class="relative">
			<button class="tool" title="Datum wählen" onclick={()=>jump.showPicker()}><CalendarClock size={16}/></button>
			<input aria-label="Datum wählen" bind:this={jump} type="date" class="absolute bottom-0 left-0 w-1 opacity-0" tabindex="-1"
				value={app.day} onchange={e=>{if(e.currentTarget.value)void showDay(e.currentTarget.value)}}/>
		</div>
	</Heading>
	{#if error}<div class="status">{error} <button onclick={()=>app.revision++}>Erneut versuchen</button></div>{/if}
	<div class="split">
		<section class="calendar scroll">
			<div class="week labels">
				{#each ['Mo','Di','Mi','Do','Fr','Sa','So'] as name}<span>{name}</span>{/each}
			</div>
			<div class="weeks" bind:clientHeight={height}>
				{#each Array(days.length/7) as _, i}
					<div class="week" data-flight="0">
						{#each days.slice(i*7,i*7+7) as day (day)}
							{@const active=app.weekly || day.startsWith(month)}
							{@const items=active ? entries.get(day) ?? [] : []}
							{@const count=items.length>lines ? Math.max(0,lines-1) : items.length}
							<button class="cell hover-row" class:compact={!lines} aria-pressed={app.day===day} onclick={()=>showDay(day)}
								aria-label={dateText(day)+', '+items.length+' Einträge'}>
								<span class="number" class:dim={!active} class:today={day===today}>{Number(day.slice(-2))}</span>
								{#each items.slice(0,lines ? count : 3) as item}
									<span class="mini" class:marker={!lines} class:done={item.kind==='task' && item.completed}>
										<span class="dot" class:ringed={item.kind==='task'} style:color={item.calendarColor}></span>
										{#if lines}<span class="truncate">{item.summary}</span>{/if}
									</span>
								{/each}
								{#if lines && items.length>count}<span class="mini sub">+{items.length-count} weitere</span>{/if}
							</button>
						{/each}
					</div>
				{/each}
			</div>
		</section>
		<aside class="flex min-h-0 flex-col" data-flight="2">
			<h2 class="section-name">{app.day===today ? 'Heute, '+dateText(today,{day:'numeric',month:'long'}) : dateText(app.day)}</h2>
			{#key app.day}
				<div class="scroll fade-list">
					{#each entries.get(app.day) ?? [] as item (item.id)}
						<Entry {item} day={app.day}/>
					{:else}
						<p class="empty">{loading?'Kalender wird geladen …':shown.some(key=>months[key]?.configured===false)?'Kein Kalender eingerichtet.':error?'Einträge möglicherweise unvollständig.':'Nichts geplant'}</p>
					{/each}
				</div>
			{/key}
		</aside>
	</div>
	<Composer day={app.day}/>
</main>

<style>
	.calendar {
		display: flex;
		flex-direction: column;
		margin-left: -4px;
	}
	.week {
		display: grid;
		grid-template-columns: repeat(7, minmax(0, 1fr));
		gap: 4px;
		padding: 4px 0;
	}
	.week + .week {
		box-shadow: inset 0 1px var(--border);
	}
	.labels {
		font-size: 11px;
		color: var(--sub);
		padding-top: 0;
	}
	.labels span {
		width: 22px;
		text-align: center;
		margin-left: 4px;
	}
	.weeks {
		display: grid;
		flex: 1;
		grid-auto-rows: minmax(38px, 1fr);
		min-height: 0;
	}
	.cell {
		display: flex;
		align-items: flex-start;
		flex-direction: column;
		text-align: left;
		padding: 4px;
		overflow: hidden;
		border-radius: 8px;
		min-height: 0;
	}
	.cell.compact {
		flex-direction: row;
		align-items: center;
	}
	.cell[aria-pressed="true"] {
		background: var(--tint);
	}
	.number {
		font-size: 12px;
		font-variant-numeric: tabular-nums;
		width: 22px;
		height: 22px;
		display: inline-grid;
		place-items: center;
		margin-bottom: 2px;
		vertical-align: middle;
	}
	.today {
		background: var(--primary);
		color: var(--primary-foreground);
		border-radius: 50%;
		font-weight: 600;
	}
	.mini {
		max-width: 100%;
		display: flex;
		align-items: center;
		gap: 4px;
		font-size: 10px;
		height: 15px;
		font-weight: 550;
		white-space: nowrap;
		overflow: hidden;
	}
	.mini.marker {
		display: inline-flex;
		vertical-align: middle;
		margin-left: 3px;
	}
	.mini .dot {
		width: 6px;
		height: 6px;
	}
	.mini .ringed {
		background: none;
		border: 1.4px solid currentColor;
	}
	.done {
		text-decoration: line-through;
		color: var(--dim);
	}
</style>
