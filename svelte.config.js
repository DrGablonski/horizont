import adapter from '@sveltejs/adapter-node';
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte';

/** @type {import('@sveltejs/kit').Config} */
const config = {
	preprocess: vitePreprocess(),
	// Svelte-5-Runes erzwingen: Legacy-Syntax (`export let`, `$:`) ist ein Compilerfehler.
	compilerOptions: { runes: true },
	kit: {
		adapter: adapter(),
		alias: {
			$lib: 'src/lib',
			$server: 'src/server'
		}
	}
};

export default config;
