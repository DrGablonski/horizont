<script lang="ts">
	import { tick } from 'svelte';
	import Plus from '@lucide/svelte/icons/plus';
	import Check from '@lucide/svelte/icons/check';
	import Pin from '@lucide/svelte/icons/pin';
	import More from '@lucide/svelte/icons/ellipsis';
	import Pencil from '@lucide/svelte/icons/pencil';
	import Trash from '@lucide/svelte/icons/trash-2';
	import X from '@lucide/svelte/icons/x';
	import { toast } from 'svelte-sonner';
	import { api } from '$lib/api';
	import { errMsg } from '$lib/errors';
	import type { Workflow, WorkflowStep } from '$lib/types';
	import { workspace } from './workspace.svelte';
	import { pager } from './pager';
	import Heading from './Heading.svelte';
	import Sheet from './Sheet.svelte';

	const app = workspace();
	let workflows = $state.raw<Workflow[]>([]);
	let loaded = $state(false);
	let error = $state('');
	let busy = $state(false);
	let menu = $state(false);
	let menuBox = $state<HTMLDivElement>();
	let next = $state('');
	let editing = $state('');
	let rename = $state('');
	let input = $state<HTMLInputElement>();
	let pinned = $state(localStorage.getItem('horizont-workflow') ?? '');
	let dialog = $state<'create' | 'edit' | 'delete' | 'reset' | 'step'>();
	let target = $state<WorkflowStep>();
	let title = $state('');
	let details = $state('');
	let failure = $state('');
	const current = $derived(
		workflows.find((w) => w.id === app.workflow) ?? workflows.find((w) => w.id === pinned) ?? workflows[0]
	);
	const index = $derived(workflows.indexOf(current));
	const done = $derived(current?.steps.filter((s) => s.done).length ?? 0);
	const total = $derived(current?.steps.length ?? 0);
	const progress = $derived(
		!total ? 'Noch keine Schritte' : done === total ? 'Erledigt' : `${done} von ${total} erledigt`
	);
	const { attach, turn } = pager(
		app,
		(step) => !busy && !!workflows[index + step],
		(step) => {
			app.workflow = workflows[index + step].id;
			next = '';
			editing = '';
			menu = false;
		}
	);

	$effect(() => {
		void app.revision;
		let current = true;
		api
			.workflows()
			.then((r) => {
				if (current) {
					workflows = r;
					error = '';
				}
			})
			.catch((e) => {
				if (current) error = errMsg(e);
			})
			.finally(() => {
				if (current) loaded = true;
			});
		return () => {
			current = false;
		};
	});
	function focusStep(node: HTMLInputElement) {
		if (document.activeElement === document.body) node.focus({ preventScroll: true });
	}

	function pin(id: string) {
		app.workflow = current.id;
		pinned = pinned === id ? '' : id;
		localStorage.setItem('horizont-workflow', pinned);
	}
	function open(kind: typeof dialog, step?: WorkflowStep) {
		menu = false;
		failure = '';
		dialog = kind;
		target = step;
		title = kind === 'edit' ? current.title : '';
		details = kind === 'edit' ? current.notes : '';
	}
	async function update(request: () => Promise<Workflow>, then?: () => void) {
		if (busy) return;
		busy = true;
		try {
			const result = await request();
			workflows = workflows.map((w) => (w.id === result.id ? result : w));
			then?.();
		} catch (e) {
			if (dialog) failure = errMsg(e);
			else toast.error(errMsg(e));
		} finally {
			busy = false;
		}
	}
	async function submit() {
		const id = current?.id;
		if (dialog === 'create' || dialog === 'delete') {
			busy = true;
			try {
				if (dialog === 'create') {
					const result = await api.createWorkflow({
						title: title.trim(),
						steps: details
							.split('\n')
							.map((s) => s.trim())
							.filter(Boolean)
					});
					workflows = [...workflows, result];
					app.workflow = result.id;
				} else {
					await api.deleteWorkflow(id);
					if (pinned === id) pin(id);
					workflows = workflows.filter((w) => w.id !== id);
					app.workflow = workflows[0]?.id ?? '';
				}
				editing = '';
				next = '';
				dialog = undefined;
			} catch (e) {
				failure = errMsg(e);
			} finally {
				busy = false;
			}
		} else {
			const close = () => {
				dialog = undefined;
			};
			if (dialog === 'edit')
				await update(() => api.updateWorkflow(id, { title: title.trim(), notes: details }), close);
			if (dialog === 'reset') await update(() => api.resetWorkflow(id), close);
			if (dialog === 'step' && target) {
				const step = target;
				await update(() => api.deleteStep(id, step.id), close);
			}
		}
	}
	function toggle(step: WorkflowStep) {
		const id = current.id;
		void update(
			() => api.updateStep(id, step.id, { done: !step.done }),
			() => {
				app.notify(step.done ? 'Schritt wieder geöffnet.' : 'Schritt erledigt.', () =>
					api.updateStep(id, step.id, { done: step.done })
				);
			}
		);
	}
	async function add() {
		if (!next.trim()) return;
		await update(
			() => api.addStep(current.id, next.trim()),
			() => {
				next = '';
			}
		);
		await tick();
		input?.focus();
	}
	function focus(node: HTMLInputElement) {
		node.select();
	}
	function keys(e: KeyboardEvent) {
		if (dialog) return;
		if (e.key === 'Escape') {
			menu = false;
			editing = '';
			if (e.target === input) next = '';
		}
		if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'n') {
			e.preventDefault();
			open('create');
		}
	}
</script>

<svelte:window onkeydown={keys} onpointerdown={e=>{if (!menuBox?.contains(e.target as Node)) menu=false}}/>

<main class="page" use:attach>
	<Heading title={current?.title ?? 'Workflows.'} accent={current?progress:''}
		prev={workflows[index-1]?.title} next={workflows[index+1]?.title} {turn}>
		{#if current}
			<button class="tool" aria-pressed={pinned===current.id} title={pinned===current.id?'Anheftung lösen':'Beim Öffnen zuerst anzeigen'}
				onclick={()=>pin(current.id)}><Pin size={16} fill={pinned===current.id?'var(--primary)':'none'}/></button>
			<div class="relative" bind:this={menuBox}>
				<button class="tool" aria-expanded={menu} title="Workflow-Optionen" onclick={()=>menu=!menu}><More size={16}/></button>
				{#if menu}
					<div class="popover right-0 min-w-max">
						<button class="menu-action" onclick={()=>open('edit')}>Bearbeiten …</button>
						<a class="menu-action" href={'/fokus/'+encodeURIComponent(current.id)}>Fokusmodus</a>
						<button class="menu-action" disabled={!done} onclick={()=>open('reset')}>Fortschritt zurücksetzen …</button>
						<hr class="my-1"/>
						<button class="menu-action danger" onclick={()=>open('delete')}>Workflow löschen …</button>
					</div>
				{/if}
			</div>
		{/if}
	</Heading>
	{#if error}<p class="status">{error} <button onclick={()=>app.revision++}>Erneut versuchen</button></p>{/if}
	{#if current}
		<div class="split">
			{#key current.id}
				<div class="scroll fade-list" data-flight="0">
					<section>
						<h2 class="section-name">Schritte</h2>
						{#if current.notes}<p class="notes sub">{current.notes}</p>{/if}
						{#each current.steps as step (step.id)}
							{@const active=step.id===current.activeStepId && !step.done}
							<div class="step hover-row row" class:dim={step.done}>
								<button class="tick" disabled={busy} aria-label={(step.done?'Wieder öffnen: ':'Erledigen: ')+step.title}
									aria-pressed={step.done} onclick={()=>toggle(step)}>{#if step.done}<Check size={12}/>{/if}</button>
								{#if editing===step.id}
									<form class="row flex-1" onsubmit={e=>{
										e.preventDefault();
										if (rename.trim()) void update(()=>api.updateStep(current.id,step.id,{title:rename.trim()}),()=>editing='');
									}}>
										<input aria-label="Schritt umbenennen" class="field flex-1" bind:value={rename} use:focus/>
										<button title="Speichern" disabled={busy || !rename.trim()}><Check size={15}/></button>
										<button type="button" title="Abbrechen" onclick={()=>editing=''}><X size={15}/></button>
									</form>
								{:else}
									<span class="flex-1 wrap-anywhere" class:line-through={step.done} class:font-semibold={active}>{step.title}</span>
									{#if active}<small class="accent">Als Nächstes</small>{/if}
									<div class="tools row">
										<button title="Umbenennen" onclick={()=>{editing=step.id;rename=step.title}}><Pencil size={14}/></button>
										<button title="Schritt löschen" onclick={()=>open('step',step)}><Trash size={14}/></button>
									</div>
								{/if}
							</div>
						{:else}<p class="empty">Noch keine Schritte</p>{/each}
					</section>
				</div>
			{/key}
			<aside class="scroll fade-list">
				<h2 class="section-name sub">Alle Workflows</h2>
				{#each workflows as workflow,i (workflow.id)}
					<button class="choice row hover-row" aria-pressed={workflow.id===current.id} onclick={()=>{if(i!==index)void turn(i-index)}}>
						<span class="truncate">{workflow.title}</span>
						<small class="dim ml-auto">{workflow.steps.filter(s=>s.done).length}/{workflow.steps.length}</small>
					</button>
				{/each}
				<button class="choice row hover-row" onclick={()=>open('create')}><Plus size={17}/>Neuer Workflow</button>
			</aside>
		</div>
		<form class="composer" onsubmit={e=>{e.preventDefault();void add()}}>
			<Plus size={16} class="accent"/>
			<input class="bare" use:focusStep placeholder="Neuer Schritt" aria-label="Neuer Schritt" bind:this={input} bind:value={next} disabled={busy}/>
			{#if next.trim()}<button class="accent font-semibold" disabled={busy}>Schritt hinzufügen</button>{/if}
		</form>
	{:else if loaded && !error}
		<div><button class="tool" onclick={()=>open('create')}><Plus size={17}/>Neuer Workflow</button></div>
	{:else if !error}Workflows werden geladen …{/if}
</main>

{#if dialog}
	{@const create=dialog==='create'}
	{@const edit=dialog==='edit'}
	{@const reset=dialog==='reset'}
	<Sheet title={create?'Neuer Workflow':edit?'Workflow bearbeiten':reset?'Fortschritt zurücksetzen?':dialog==='step'?'Schritt löschen?':'Workflow löschen?'}
		accept={create?'Workflow anlegen':edit?'Workflow speichern':reset?'Zurücksetzen':'Löschen'} {submit} {busy}
		error={failure} disabled={(create||edit) && !title.trim()} danger={!create && !edit} cancel={()=>dialog=undefined}>
		{#if create || edit}
			<label class="form-row">Titel<input class="field" placeholder="z. B. Umzug vorbereiten" bind:value={title}/></label>
			<label class="form-row">{create?'Schritte':'Notizen'}<textarea rows="7" class="field" bind:value={details}></textarea></label>
			{#if create}<p class="sub text-xs ml-[104px]">Ein Schritt pro Zeile. Du kannst später weitere ergänzen.</p>{/if}
		{:else if reset}
			{done} von {total} Schritten werden wieder geöffnet.
		{:else}„{target?.title ?? current.title}“ wirklich löschen?{/if}
	</Sheet>
{/if}

<style>
	section {
		max-width: 720px;
	}
	.notes {
		font-size: 15px;
		white-space: pre-wrap;
		overflow-wrap: anywhere;
		margin-bottom: 12px;
	}
	.step,
	.choice {
		border-radius: 8px;
		min-height: 36px;
		font-size: 15px;
		padding: 4px 8px;
		margin: 0 -8px;
		gap: 10px;
	}
	.tools {
		opacity: 0;
	}
	.step:hover .tools,
	.tools:focus-within {
		opacity: 1;
	}
	.choice {
		width: calc(100% + 16px);
		color: var(--sub);
	}
	.choice[aria-pressed="true"] {
		background: var(--tint);
		color: var(--foreground);
		font-weight: 550;
	}
	small {
		font-size: 11px;
		font-weight: 400;
	}
</style>
