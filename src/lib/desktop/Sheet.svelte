<script lang="ts">
	import { onMount, type Snippet } from 'svelte';
	let {
		title,
		children,
		accept,
		cancel,
		submit,
		disabled = false,
		busy = false,
		error = '',
		danger = false
	}: {
		title: string;
		children: Snippet;
		accept: string;
		cancel: () => void;
		submit: () => void;
		disabled?: boolean;
		busy?: boolean;
		error?: string;
		danger?: boolean;
	} = $props();
	let dialog: HTMLDialogElement;
	let edited = $state(false);
	let discarding = $state(false);
	function dismiss() {
		if (busy) return;
		if (discarding) discarding = false;
		else if (edited && !danger) discarding = true;
		else cancel();
	}
	onMount(() => {
		dialog.showModal();
		dialog.querySelector('input')?.focus();
		return () => dialog.close();
	});
</script>

<dialog bind:this={dialog} aria-label={title} oncancel={e=>{e.preventDefault(); dismiss()}}>
	{#if discarding}
		<fieldset><h2>Entwurf verwerfen?</h2></fieldset>
		<footer>
			<button class="tool" onclick={dismiss}>Weiter bearbeiten</button>
			<button class="primary destructive" onclick={cancel}>Verwerfen</button>
		</footer>
	{/if}
	<form hidden={discarding} oninput={()=>edited=true} onchange={()=>edited=true}
		onsubmit={e=>{e.preventDefault(); if(!busy && !disabled && !discarding) submit()}}>
		<fieldset disabled={busy}>
			<h2>{title}</h2>
			{@render children()}
			{#if error}<p role="alert" class="danger">{error}</p>{/if}
		</fieldset>
		<footer>
			<button class="tool" type="button" disabled={busy} onclick={dismiss}>Abbrechen</button>
			<button class="primary" class:destructive={danger} disabled={disabled || busy}>{busy?'Bitte warten …':accept}</button>
		</footer>
	</form>
</dialog>

<style>
	dialog {
		margin: auto;
		width: 440px;
		max-height: 90dvh;
		border: 1px solid var(--border);
		border-radius: 14px;
		box-shadow: 0 12px 64px #0004;
		color: var(--foreground);
		background: var(--card);
	}
	dialog::backdrop {
		background: #0005;
	}
	fieldset {
		padding: 24px 24px 16px;
		display: flex;
		flex-direction: column;
		gap: 16px;
		min-width: 0;
	}
	h2 {
		font-weight: 650;
		font-size: 14px;
		margin-bottom: 6px;
	}
	footer {
		padding: 16px 24px;
		display: flex;
		justify-content: space-between;
		border-top: 1px solid var(--border);
	}
	footer .destructive {
		background: var(--destructive);
	}
</style>
