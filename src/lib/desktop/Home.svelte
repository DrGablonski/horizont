<script lang="ts">
	import { api } from '$lib/api';
	import { errMsg } from '$lib/errors';
	import { shiftDayKey, todayKey } from '$lib/dates';
	import type { MainEventsResponse, EventItem } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import { dateText, sortEntries } from './entries';
	import { pager } from './pager';
	import Heading from './Heading.svelte';
	import Entry from './Entry.svelte';
	import Composer from './Composer.svelte';

	const app = workspace();
	const names = ['Vergangenheit', 'Jetzt', 'Zukunft'];
	const { attach, turn } = pager(
		app,
		(step) => !!names[app.period + step],
		(step) => {
			app.period += step;
		}
	);
	let data = $state.raw<MainEventsResponse>();
	let error = $state('');
	$effect(() => {
		void app.revision;
		let current = true;
		api
			.mainEvents()
			.then((r) => {
				if (current) {
					data = r;
					error = r.error ?? '';
				}
			})
			.catch((e) => {
				if (current) error = errMsg(e);
			});
		return () => {
			current = false;
		};
	});
	const today = $derived(data?.todayKey ?? todayKey());
	const current = $derived([today, shiftDayKey(today, 1), shiftDayKey(today, 2)]);
	const groups = $derived.by(() => {
		const map = new Map<string, EventItem[]>();
		for (const panel of data?.panels ?? [])
			for (const day of panel.days) {
				const events = day.events.filter((e) => app.visible(e) && !(e.kind === 'task' && e.completed));
				if (events.length) map.set(day.dayKey, sortEntries([...(map.get(day.dayKey) ?? []), ...events]));
			}
		return map;
	});
	const filteredEmpty = $derived(
		!groups.size &&
			app.hidden.length > 0 &&
			data?.panels.some((panel) =>
				panel.days.some((day) => day.events.some((item) => item.kind !== 'task' || !item.completed))
			)
	);
	const days = $derived(
		app.period === 1
			? current
			: app.period === 0
				? [...groups.keys()]
						.filter((k) => k < today)
						.sort()
						.reverse()
				: [...groups.keys()].filter((k) => k > current[2]).sort()
	);
	const accent = $derived(
		app.period === 1
			? dateText(today)
			: data?.panels.find((p) => p.id === (app.period === 0 ? 'past' : 'future'))?.subtitle
	);
</script>

<main class="page" use:attach>
	<Heading title={names[app.period]+'.'} {accent} prev={names[app.period-1]} next={names[app.period+1]} {turn}/>
	{#if error}
		<div class="status">{error} <button class="tool" onclick={()=>void app.refresh()}>Erneut versuchen</button></div>
	{/if}
	{#if data?.configured}
		{#key app.period}
			<div class="scroll fade-list flex-1">
				{#if filteredEmpty}
					Keine Einträge in den ausgewählten Kalendern.
					<button class="tool" onclick={()=>app.hidden=[]}>Filter zurücksetzen</button>
				{:else}
					<div class="days" class:current={app.period===1}>
						{#each days as day, i (day)}
							{@const events=groups.get(day) ?? []}
							<section>
								<h2 data-flight={i%3} data-depth="0" class="section-name" class:sub={day!==today}>
									{app.period===1 ? ['Heute','Morgen',dateText(day,{weekday:'long'})][i] : dateText(day)}
								</h2>
								{#each events as item, row (item.id)}
									<div data-flight={i%3} data-depth={row+1}><Entry {item} {day}/></div>
								{:else}
									<p data-flight={i%3} data-depth="1" class="empty">Nichts geplant</p>
								{/each}
							</section>
						{:else}
							<p data-flight="0" class="sub col-span-full">{app.period===0 ? 'In diesem Zeitraum gibt es keine Einträge.' : 'Danach ist noch nichts geplant.'}</p>
						{/each}
					</div>
				{/if}
			</div>
		{/key}
		<Composer day={today}/>
	{:else if data}
		<p>Kein Kalender verbunden. <a class="accent" href="/einstellungen?bereich=Kalenderquellen">Einstellungen öffnen</a></p>
	{:else if !error}
		<p class="dim">Einträge werden geladen …</p>
	{/if}
</main>

<style>
	.days {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(230px, 1fr));
		gap: 24px 36px;
	}
	.current {
		grid-template-columns: 1.35fr 1fr 1fr;
	}
	section {
		min-width: 0;
	}
</style>
