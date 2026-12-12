<script lang="ts">
	// QR-Code als SVG (ohne externe Dienste): z. B. für die Server-Adresse in
	// der Headless-Ersteinrichtung, damit Geräte sie per Scan übernehmen.
	import { encodeQr } from '$lib/qrcode';

	let { value, size = 160 }: { value: string; size?: number } = $props();

	const matrix = $derived(value ? encodeQr(value) : null);

	// Ein <path> aus allen dunklen Modulen (kompakt), Quiet-Zone 4 Module.
	const path = $derived.by(() => {
		if (!matrix) return '';
		const margin = 4;
		let d = '';
		for (let y = 0; y < matrix.size; y++) {
			for (let x = 0; x < matrix.size; x++) {
				if (matrix.modules[y][x]) d += `M${x + margin} ${y + margin}h1v1h-1z`;
			}
		}
		return d;
	});
</script>

{#if matrix}
	<svg
		width={size}
		height={size}
		viewBox="0 0 {matrix.size + 8} {matrix.size + 8}"
		role="img"
		aria-label="QR-Code für {value}"
		shape-rendering="crispEdges"
	>
		<rect width="100%" height="100%" fill="#ffffff" />
		<path d={path} fill="#000000" />
	</svg>
{:else}
	<div
		class="flex items-center justify-center rounded-lg border border-dashed border-border text-center text-xs text-muted-foreground"
		style="width:{size}px;height:{size}px"
	>
		Text zu lang für QR-Code
	</div>
{/if}