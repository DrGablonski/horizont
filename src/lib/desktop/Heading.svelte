<script lang="ts">
	import type { Snippet } from 'svelte';
	import Left from '@lucide/svelte/icons/chevron-left';
	import Right from '@lucide/svelte/icons/chevron-right';

	let {
		title,
		accent = '',
		prev = '',
		next = '',
		turn,
		children
	}: {
		title: string;
		accent?: string;
		prev?: string;
		next?: string;
		turn?: (step: number) => void;
		children?: Snippet;
	} = $props();
</script>

<div class="heading">
	<div class="headline" aria-live="polite">
		<h1 {title}>{title}</h1>
		{#if accent}<span class="script">{accent}</span>{/if}
	</div>
	<div class="row">
		{@render children?.()}
		{#if turn}
			<div class="arrows">
				<button class="tool" aria-label={prev || 'Zurück'} title={prev} disabled={!prev} onclick={()=>turn?.(-1)}>
					<Left size={18}/>
				</button>
				<button class="tool" aria-label={next || 'Weiter'} title={next} disabled={!next} onclick={()=>turn?.(1)}>
					<Right size={18}/>
				</button>
			</div>
		{/if}
	</div>
</div>

<style>
	.arrows {
		display: flex;
		gap: 2px;
	}
	.arrows .tool {
		padding: 5px 6px;
		color: var(--dim);
	}
	button:disabled {
		visibility: hidden;
	}
</style>
