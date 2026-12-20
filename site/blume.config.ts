import { defineConfig } from "blume";

// Öffentliche Adresse der Website (NetBird-Reverse-Proxy → Docker-Stack auf CT 100).
// Per Umgebungsvariable überschreibbar, z. B. für eine andere Domain.
const site = process.env.HORIZONT_SITE_URL ?? "https://horizont.lab.ga-hott.de";

export default defineConfig({
	title: "Horizont",
	description:
		"Horizont ist ein intuitiver, selbst gehosteter Open-Source-Kalender für eine Person – mit Apps für macOS, iPhone und iPad, CalDAV-Anbindung und KI-Assistent über MCP.",
	logo: "/favicon.svg",
	// Die Doku liegt unter /docs/…, die Startseite (pages/index.astro) gehört uns.
	basePath: "/docs",
	deployment: { site },
	i18n: {
		defaultLocale: "de",
		locales: [{ code: "de", label: "Deutsch" }],
	},
	github: { owner: "DrGablonski", repo: "horizont", branch: "main" },
	theme: {
		mode: "dark",
		accent: { light: "#B4551D", dark: "#E8975A" },
		radius: "md",
		fonts: { display: "manrope", body: "inter" },
	},
});
