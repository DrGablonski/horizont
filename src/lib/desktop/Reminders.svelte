<script lang="ts">
	import { workspace } from './workspace.svelte';
	const r = workspace().reminders;
	const supported = typeof Notification !== 'undefined';
	let permission = $state(supported ? Notification.permission : 'denied');
	async function toggle() {
		if (!r.enabled) permission = await Notification.requestPermission();
		r.enabled = !r.enabled && permission === 'granted';
		r.store();
	}
	$effect(() => r.store());
</script>

<section>
	<label>Mitteilungen in diesem Browser
		<input class="switch" type="checkbox" checked={r.enabled && permission==='granted'}
			disabled={permission==='denied'} onchange={toggle}/>
	</label>
	<p class="dim">{!supported?'Dieser Browser unterstützt keine Mitteilungen.':permission==='denied'?
		'Mitteilungen sind in den Browser-Einstellungen gesperrt.':'Horizont muss in einem Tab geöffnet bleiben.'}</p>
</section>
<fieldset disabled={!r.enabled || permission!=='granted'}>
	<label>Vor Terminen erinnern<input class="switch" type="checkbox" bind:checked={r.events}/></label>
	{#if r.events}
		<label>Zeitpunkt
			<select class="field" bind:value={r.minutes}>
				{#each [5,10,15,30,60] as min}<option value={min}>{min} Minuten vorher</option>{/each}
			</select>
		</label>
	{/if}
	<label>Tagesplan<input class="switch" type="checkbox" bind:checked={r.agenda}/></label>
	<label>Überfällige Aufgaben<input class="switch" type="checkbox" bind:checked={r.overdue}/></label>
	{#if r.agenda || r.overdue}<label>Täglich um<input class="field" type="time" bind:value={r.at}/></label>{/if}
</fieldset>

<style>
	section {
		padding-bottom: 14px;
		border-bottom: 1px solid var(--border);
	}
	label {
		display: flex;
		align-items: center;
		justify-content: space-between;
		font-size: 15px;
	}
	p {
		font-size: 11px;
	}
	fieldset {
		display: grid;
		gap: 20px;
	}
	fieldset:disabled {
		opacity: 0.6;
	}
</style>
