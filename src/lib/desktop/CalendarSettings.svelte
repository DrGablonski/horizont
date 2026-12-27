<script lang="ts">
	import More from '@lucide/svelte/icons/ellipsis';
	import Star from '@lucide/svelte/icons/star';
	import { toast } from 'svelte-sonner';
	import { api } from '$lib/api';
	import { errMsg } from '$lib/errors';
	import type { ConnectionView, CalendarView, CalendarUpdateInput } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import Sheet from './Sheet.svelte';

	let { connection, reload }: { connection: ConnectionView; reload: () => Promise<void> } = $props();
	const app = workspace();
	let busy = $state(false);
	let error = $state('');
	let dialog = $state<'create' | 'rename' | 'delete' | 'primary'>();
	let target = $state<CalendarView>();
	let name = $state('');
	let color = $state('#2563eb');
	let menu = $state('');
	let panel = $state<HTMLDivElement>();

	function open(type: typeof dialog, c?: CalendarView) {
		menu = '';
		dialog = type;
		name = type === 'rename' ? (c?.name ?? '') : '';
		target = c;
		error = '';
	}

	async function update(request: () => Promise<unknown>) {
		if (busy) return;
		busy = true;
		try {
			await request();
			await app.refreshSources();
			if (dialog === 'primary') await reload();
			dialog = undefined;
		} catch (e) {
			error = errMsg(e);
			if (!dialog) toast.error(error);
		} finally {
			busy = false;
		}
	}
	function patch(c: CalendarView, change: CalendarUpdateInput) {
		if ((change.hidden || change.writeDisabled) && c.isDefault) change.isDefault = false;
		void update(() => api.updateCalendar(c.id, change));
	}
	function submit() {
		const c = target;
		if (dialog === 'primary') void update(() => api.setPrimaryConnection(connection.id));
		if (dialog === 'create')
			void update(() => api.createCalendar({ connectionId: connection.id, name: name.trim(), color }));
		if (dialog === 'rename' && c) patch(c, { name: name.trim() });
		if (dialog === 'delete' && c && name === c.name) void update(() => api.deleteCalendar(c.id, name));
	}
</script>

<svelte:window onpointerdown={e=>{if(!panel?.contains(e.target as Node))menu=''}}
	onkeydown={e=>{if(menu && e.key==='Escape'){e.preventDefault();menu=''}}}/>

{#each app.calendars.filter(c=>c.connectionId===connection.id) as c (c.id)}
	<div class="source row">
		<input type="color" aria-label={'Farbe von '+c.name} value={c.color} disabled={busy} onchange={e=>patch(c,{color:e.currentTarget.value})}/>
		<span class="flex-1 truncate">{c.name}</span>
		<button disabled={busy || c.hidden || !c.writable} title="Standardkalender" aria-pressed={c.isDefault}
			onclick={()=>patch(c,{isDefault:!c.isDefault})}><Star size={15} fill={c.isDefault?'var(--primary)':'none'}/></button>
		<label class="row">Sichtbar<input type="checkbox" class="switch" disabled={busy} checked={!c.hidden}
			onchange={()=>patch(c,{hidden:!c.hidden})}/></label>
		<label class="row">Beschreibbar<input type="checkbox" class="switch" disabled={busy || (!c.writable && !c.writeDisabled)}
			checked={c.writable && !c.writeDisabled} onchange={()=>patch(c,{writeDisabled:!c.writeDisabled})}/></label>
		<div class="relative">
			<button class="tool" aria-label={'Optionen für '+c.name} onclick={()=>menu=c.id}><More size={16}/></button>
			{#if menu===c.id}
				<div class="popover right-0 min-w-max" bind:this={panel}>
					<button class="menu-action" onclick={()=>open('rename',c)}>Umbenennen …</button>
					<button class="menu-action" disabled={!c.colorOverride} onclick={()=>{menu='';patch(c,{color:null})}}>Originalfarbe verwenden</button>
					<button class="menu-action danger" onclick={()=>open('delete',c)}>Löschen …</button>
				</div>
			{/if}
		</div>
	</div>
{/each}
<div class="row">
	<button class="tool" onclick={()=>open('create')}>Neuer Kalender …</button>
	{#if connection.role!=='primary'}
		<button class="tool" onclick={()=>open('primary')}>Zur Hauptverbindung machen …</button>
	{/if}
</div>

{#if dialog}
	{@const deleting=dialog==='delete'}
	{@const primary=dialog==='primary'}
	<Sheet title={primary?'Hauptverbindung ändern?':deleting?'Kalender löschen?':dialog==='create'?'Neuer Kalender':'Kalender umbenennen'}
		accept={primary?'Zur Hauptverbindung machen':deleting?'Löschen':dialog==='create'?'Kalender anlegen':'Kalender speichern'}
		danger={deleting} disabled={!primary && (!name.trim() || (deleting && name!==target?.name))}
		{busy} {error} {submit} cancel={()=>dialog=undefined}>
		{#if primary}
			„{connection.name}“ für Workflows und als Standard für neue Einträge verwenden?
		{:else}
			{#if deleting}
				<p>Der Kalender und alle seine Einträge werden auf dem Server gelöscht. Gib zur Bestätigung „{target?.name}“ ein.</p>
			{/if}
			<label class="form-row">Name<input class="field" bind:value={name} required/></label>
			{#if dialog==='create'}<label class="form-row">Farbe<input type="color" bind:value={color}/></label>{/if}
		{/if}
	</Sheet>
{/if}

<style>
	.source {
		border-top: 1px solid var(--border);
		padding-top: 8px;
	}
	.source label {
		font-size: 11px;
	}
</style>
