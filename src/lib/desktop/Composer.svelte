<script lang="ts">
	import { tick, onMount } from 'svelte';
	import { goto } from '$app/navigation';
	import Plus from '@lucide/svelte/icons/plus';
	import Clock from '@lucide/svelte/icons/clock';
	import Calendar from '@lucide/svelte/icons/calendar-days';
	import { toast } from 'svelte-sonner';
	import { api } from '$lib/api';
	import { errMsg } from '$lib/errors';
	import { dayKey, dayLabel, timeShort, todayKey } from '$lib/dates';
	import { workspace } from './workspace.svelte';
	import { draft, taskInput, eventInput, calendarsFor, suggested, type Draft } from './entries';
	import TimeFields from './TimeFields.svelte';
	import Sheet from './Sheet.svelte';

	let { day }: { day: string } = $props();
	const app = workspace();
	let text = $state('');
	let time = $state('');
	let picked = $state<string>();
	let date = $derived(picked ?? day);
	let input: HTMLInputElement;
	let form: HTMLFormElement;
	let picker = $state('');
	let editor = $state<Draft>();
	let previousTime = '';
	let previousDay = $state<string>();
	let task = $state(true);
	let calendarId = $state('');
	let busy = $state(false);
	let error = $state('');
	const choices = $derived(calendarsFor(app.calendars, task));

	$effect(() => {
		void day;
		picked = undefined;
	});

	onMount(() => {
		if (document.activeElement === document.body) input.focus({ preventScroll: true });
	});

	function reset() {
		text = '';
		time = '';
		picked = undefined;
		picker = '';
		error = '';
	}
	function nextHour() {
		const next = new Date();
		next.setHours(next.getHours() + 1, 0, 0, 0);
		time = timeShort(+next);
		if (!date) picked = undefined;
		if (date === todayKey()) picked = dayKey(+next);
	}
	function prepare(asTask: boolean) {
		task = asTask;
		if (!task && !time) nextHour();
		const d = draft(date || day, task ? '' : time);
		d.summary = text.trim();
		if (task) d.day = date;
		calendarId = suggested(choices)?.id ?? '';
		error = '';
		picker = '';
		return d;
	}
	async function open(asTask: boolean) {
		if (busy || !(await app.finish())) return;
		previousTime = time;
		previousDay = picked;
		editor = prepare(asTask);
	}
	function cancel() {
		editor = undefined;
		time = previousTime;
		picked = previousDay;
	}
	async function create() {
		if (busy || !(await app.finish())) return;
		const d = prepare(!time);
		if (!calendarId) await open(task);
		else void save(d);
	}
	async function save(d: Draft) {
		if (busy || !calendarId) return;
		const target = calendarId;
		busy = true;
		try {
			if (task) await api.createTask({ ...taskInput(d), calendarId });
			else await api.createEvent({ ...eventInput(d), recurrence: d.recurrence || undefined, calendarId });
			app.revision++;
			editor = undefined;
			reset();
			toast(task ? 'Aufgabe angelegt.' : 'Termin angelegt.', {
				action: d.day
					? {
							label: 'Im Kalender zeigen',
							onClick: () => {
								app.hidden = app.hidden.filter((id) => id !== target);
								app.day = d.day;
								void goto(`/archiv?monat=${d.day.slice(0, 7)}`);
							}
						}
					: undefined
			});
		} catch (e) {
			error = errMsg(e);
			if (!editor) toast.error(error);
		} finally {
			busy = false;
		}
		await tick();
		if (!editor) input?.focus();
	}
	function keys(e: KeyboardEvent) {
		if (editor || document.querySelector('dialog[open]')) return;
		if (e.key === 'Escape' && form.contains(e.target as Node)) {
			e.preventDefault();
			if (picker) picker = '';
			else reset();
		}
		if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'n') {
			e.preventDefault();
			void open(!e.shiftKey);
		}
	}
</script>

<svelte:window onkeydown={keys} onpointerdown={e=>{if (!form.contains(e.target as Node)) picker=''}}/>

<form class="composer relative" bind:this={form} onsubmit={e=>{e.preventDefault(); if(text.trim()) create()}}>
	<button type="button" class="accent" title="Neuer Eintrag" aria-expanded={picker==='new'} onclick={()=>picker=picker==='new'?'':'new'}><Plus size={16}/></button>
	<input class="bare" aria-label="Aufgabe oder Termin" placeholder="Aufgabe oder Termin" bind:value={text} bind:this={input}
		onfocus={()=>picker=''} disabled={busy}/>
	{#if text.trim()}
		<button type="button" onclick={()=>open(!time)}>Mehr …</button>
		<button class="accent font-semibold" disabled={busy}>{time?'Termin':'Aufgabe'} anlegen</button>
	{/if}
	<button class="row text-xs" type="button" class:accent={date} title="Datum" onclick={()=>picker=picker==='day'?'':'day'}>
		<Calendar size={14}/>{date ? dayLabel(date) : 'Ohne Datum'}
	</button>
	<button class="row text-xs" type="button" class:accent={time} title="Uhrzeit setzen" onclick={()=>{
		if (!time) nextHour();
		picker=picker==='time'?'':'time';
	}}><Clock size={14}/>{time}</button>
	{#if picker}
		<div class="popover bottom-full mb-2" class:right-0={picker!=='new'} class:left-0={picker==='new'}>
			{#if picker==='new'}
				<button type="button" class="menu-action" onclick={()=>open(true)}>Neue Aufgabe</button>
				<button type="button" class="menu-action" onclick={()=>open(false)}>Neuer Termin</button>
			{:else if picker==='day'}
				<input class="field" aria-label="Datum" type="date" value={date} onchange={e=>{
					picked=e.currentTarget.value; if(!picked)time=''; picker='';
				}}/>
				<button class="menu-action" type="button" onclick={()=>{picked=date?'':undefined;time='';picker=''}}>
					{date?'Ohne Datum':dayLabel(day)}
				</button>
			{:else}
				<input class="field" type="time" aria-label="Uhrzeit" bind:value={time}/>
				<button class="menu-action" type="button" onclick={()=>{time='';picker=''}}>Ohne Uhrzeit</button>
			{/if}
		</div>
	{/if}
</form>

{#if editor}
	<Sheet title={task?'Neue Aufgabe':'Neuer Termin'} accept={task?'Aufgabe anlegen':'Termin anlegen'}
		disabled={!editor.summary.trim() || !calendarId} {busy} {error} {cancel}
		submit={()=>{if(editor) void save(editor)}}>
		<label class="form-row">Titel<input class="field" placeholder="Titel" bind:value={editor.summary} required/></label>
		<label class="form-row">Kalender
			<select class="field" bind:value={calendarId} required>
				<option value="" disabled>{choices.length?'Kalender wählen':'Kein beschreibbarer Kalender'}</option>
				{#each choices as c}<option value={c.id}>{[c.name,c.connectionName].filter(Boolean).join(' · ')}</option>{/each}
			</select>
		</label>
		{#if task}
			<label class="form-row">Kategorie
				<select class="field" bind:value={editor.category}>
					<option value="">Ohne Kategorie</option>
					{#each app.categories as c}<option>{c.name}</option>{/each}
				</select>
			</label>
		{:else}
			<label class="form-row">Ort<input class="field" placeholder="Optional" bind:value={editor.location}/></label>
		{/if}
		<TimeFields bind:d={editor} {task}/>
		{#if !task}
			<label class="form-row">Wiederholen
				<select class="field" bind:value={editor.recurrence}>
					<option value="">Nie</option><option value="daily">Täglich</option>
					<option value="weekly">Wöchentlich</option><option value="monthly">Monatlich</option>
					<option value="yearly">Jährlich</option>
				</select>
			</label>
		{/if}
		<details>
			<summary class="sub cursor-pointer">Weitere Angaben</summary>
			<label class="form-row mt-3">Notizen<textarea class="field" bind:value={editor.description}></textarea></label>
			{#if task}<label class="form-row mt-3">Erledigt<input type="checkbox" class="switch" bind:checked={editor.completed}/></label>{/if}
		</details>
	</Sheet>
{/if}
