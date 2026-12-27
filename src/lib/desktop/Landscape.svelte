<script module lang="ts">
	// Gleicher Zufallsstrom und gleiche Stützpunkte wie in HorizonSilhouette.swift.
	function landscape() {
		let seed = 1729;
		type Point = [number, number];
		function ridge(points: Point[], size: number, drop: number) {
			const line: Point[] = [points[0]];
			function segment(a: Point, b: Point, amplitude: number) {
				if (b[0] - a[0] < 5) {
					line.push(b);
					return;
				}
				seed = (seed * 16807) % 2147483647;
				const middle: Point = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2 + (seed / 2147483647 - 0.5) * amplitude];
				segment(a, middle, amplitude * 0.65);
				segment(middle, b, amplitude * 0.65);
			}
			for (let i = 1; i < points.length; i++) segment(points[i - 1], points[i], size);
			return `${line.map(([x, y]) => `${x},${(62 + (y + drop) * 0.3).toFixed(2)}`).join(' ')} 1600,213 0,213`;
		}
		return [
			ridge(
				[
					[0, 140],
					[186, 93],
					[290, 121],
					[362, 88],
					[413, 112],
					[494, 84],
					[533, 111],
					[566, 106],
					[649, 146],
					[729, 128],
					[810, 166],
					[903, 135],
					[950, 146],
					[1042, 112],
					[1083, 125],
					[1202, 65],
					[1285, 92],
					[1371, 71],
					[1600, 130]
				],
				24,
				70
			),
			ridge(
				[
					[0, 85],
					[160, 122],
					[268, 91],
					[321, 123],
					[355, 117],
					[485, 166],
					[609, 125],
					[674, 159],
					[701, 155],
					[776, 180],
					[835, 173],
					[930, 188],
					[995, 150],
					[1093, 157],
					[1153, 116],
					[1220, 137],
					[1360, 112],
					[1600, 142]
				],
				20,
				130
			),
			ridge(
				[
					[0, 77],
					[86, 19],
					[121, 53],
					[159, 41],
					[198, 92],
					[235, 78],
					[283, 124],
					[352, 144],
					[421, 177],
					[531, 169],
					[668, 197],
					[776, 217],
					[867, 222],
					[976, 196],
					[1051, 170],
					[1191, 161],
					[1336, 76],
					[1371, 85],
					[1450, 29],
					[1493, 57],
					[1528, 39],
					[1600, 81]
				],
				19,
				180
			)
		];
	}
	const ridges = landscape();
</script>

<script lang="ts">
	import { workspace } from './workspace.svelte';
	const app = workspace();
</script>

<div class="landscape" aria-hidden="true">
	{#each ridges as points, i}
		<svg viewBox="0 0 1600 212" preserveAspectRatio="none"
			style:transform={'translateX(' + (-app.travel * [8,20,38][i] % (innerWidth * 2.2)) + 'px)'}>
			<defs><polygon id={'ridge'+i} {points} /></defs>
			{#each [-2,-1,0,1,2] as tile}
				<use href={'#ridge'+i} transform={'translate('+((tile+Math.abs(tile%2))*1600)+' 0) scale('+(tile%2 ? -1 : 1)+' 1)'}/>
			{/each}
		</svg>
	{/each}
</div>

<style>
	.landscape {
		position: absolute;
		inset: 0 0 auto;
		height: 212px;
		overflow: hidden;
		pointer-events: none;
		background: linear-gradient(#a5cdea, #c3def1 34%, #dde8ee 46%, #ffe6c8 58%, #ffd2a3 66%);
		--far: #d3b3b4;
		--near: #ebcfbf;
	}
	:global(.dark) .landscape {
		background: linear-gradient(#0a1329, #17234a 34%, #5d4d76 46%, #e08f80 58%, #ffbd87 66%);
		--far: #2c3767;
		--near: #18244a;
	}
	svg {
		position: absolute;
		width: 110%;
		height: 100%;
		left: -5%;
		overflow: visible;
		fill: var(--background);
	}
	svg:first-child {
		fill: var(--far);
	}
	svg:nth-child(2) {
		fill: var(--near);
	}
	@media (prefers-reduced-motion: reduce) {
		svg {
			transform: none !important;
			transition: none;
		}
	}
</style>
