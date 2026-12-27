<script lang="ts">
	import { dayKey, timeShort, todayKey } from '$lib/dates';
	import type { Draft } from './entries';

	let { d = $bindable(), task }: { d: Draft; task: boolean } = $props();

	function start(day: string, time: string) {
		const value = (date: string, clock: string) => new Date(`${date}T${clock || '00:00'}`).getTime();
		const duration = value(d.endDay, d.endTime) - value(d.day, d.time);
		d.day = day;
		d.time = time;
		if (!day || !time || !Number.isFinite(duration)) return;
		const end = value(day, time) + duration;
		d.endDay = dayKey(end);
		d.endTime = timeShort(end);
	}
</script>

{#if task}
	<label class="form-row">Fälligkeit
		<input class="switch" type="checkbox" checked={!!d.day} onchange={e=>{
			d.day=e.currentTarget.checked ? todayKey() : ''; d.time='';
		}}/>
	</label>
	{#if d.day}
		<label class="form-row">Fällig am<input class="field" type="date" required bind:value={d.day}/></label>
		<label class="form-row">Uhrzeit<input class="field" type="time" bind:value={d.time}/></label>
	{/if}
{:else}
	<label class="form-row">Ganztägig
		<input type="checkbox" class="switch" bind:checked={d.allDay}/>
	</label>
	<div class="form-row">
		Beginn
		<div class="row">
			<input aria-label="Beginn" class="field flex-1" type="date" required value={d.day} onchange={e=>start(e.currentTarget.value,d.time)}/>
			{#if !d.allDay}
				<input aria-label="Beginn Uhrzeit" class="field" type="time" required value={d.time} onchange={e=>start(d.day,e.currentTarget.value)}/>
			{/if}
		</div>
	</div>
	<div class="form-row">
		Ende
		<div class="row">
			<input aria-label="Ende" class="field flex-1" type="date" required bind:value={d.endDay}/>
			{#if !d.allDay}
				<input aria-label="Ende Uhrzeit" class="field" type="time" required bind:value={d.endTime}/>
			{/if}
		</div>
	</div>
{/if}
