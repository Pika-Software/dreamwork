// @ts-check
import { readFileSync, existsSync } from 'node:fs';
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import { satteri } from '@astrojs/markdown-satteri';

const REPOSITORY = 'https://github.com/Pika-Software/dreamwork';

// written by `generate_docs.py --format starlight --sidebar src/generated/api-sidebar.json`
const sidebarPath = new URL('./src/generated/api-sidebar.json', import.meta.url);
const apiSidebar = existsSync(sidebarPath) ? JSON.parse(readFileSync(sidebarPath, 'utf-8')) : [];

// hand-written pages in src/content/docs/guides get their own group in front of the API
const guidesPath = new URL('./src/content/docs/guides', import.meta.url);
const guides = existsSync(guidesPath) ? [{ label: 'Guides', items: [{ autogenerate: { directory: 'guides' } }] }] : [];

// GitHub Pages serves the site from /<repository>, the workflow passes it in
const base = process.env.DOCS_BASE || '/';

export default defineConfig({
	site: process.env.DOCS_SITE || undefined,
	base,
	markdown: {
		// `## Title {#id}` keeps the anchors of the generated API pages, quotes in code stay straight
		processor: satteri({ features: { headingAttributes: true, smartPunctuation: false } }),
	},
	integrations: [
		starlight({
			title: 'dreamwork',
			description: 'A cross-realm Lua runtime and package manager for Garry\'s Mod.',
			social: [{ icon: 'github', label: 'GitHub', href: REPOSITORY }],
			customCss: ['@fontsource-variable/inter', '@fontsource-variable/jetbrains-mono', './src/styles/api.css'],
			components: {
				SiteTitle: './src/components/SiteTitle.astro',
			},
			head: [{ tag: 'script', attrs: { type: 'module', src: `${base.replace(/\/$/, '')}/copy-code.js` } }],
			tableOfContents: { minHeadingLevel: 2, maxHeadingLevel: 3 },
			lastUpdated: false,
			sidebar: [...guides, ...apiSidebar],
		}),
	],
});
