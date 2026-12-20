import { defineConfig } from "blume";

// Projektseite auf GitHub Pages: https://drgablonski.github.io/horizont/
// Mit eigener Domain: deployment.site auf die Domain setzen und base entfernen.
export default defineConfig({
	title: "Horizont",
	description:
		"Selbst gehosteter Kalender für eine Person – Vergangenheit, Jetzt und Zukunft auf einen Blick.",
	logo: "/favicon.svg",
	// Die Doku liegt unter /docs/…, die Startseite (pages/index.astro) gehört uns.
	basePath: "/docs",
	deployment: {
		site: "https://drgablonski.github.io",
		base: "/horizont",
	},
	github: { owner: "DrGablonski", repo: "horizont", branch: "main" },
	theme: {
		mode: "dark",
		accent: { light: "#B4551D", dark: "#E8975A" },
		radius: "md",
		fonts: { display: "manrope", body: "inter" },
	},
});
