import { tick } from 'svelte';
import { prefersReducedMotion } from 'svelte/motion';
import type { Workspace } from './workspace.svelte';

/** Gemeinsame Blätterbewegung für die drei Hauptansichten. */
export function pager(app: Workspace, canTurn: (step: number) => boolean, change: (step: number) => void) {
	let root: HTMLElement;
	let busy = false;
	let distance = 0;
	let timer: ReturnType<typeof setTimeout>;
	let locked = false;
	let scrolling = false;
	let dragged = 0;

	// Einträge einer Spalte folgen der Überschrift mit leichtem Versatz.
	function draw(offset: number) {
		const away = Math.min(1, Math.abs(offset));
		function move(element: HTMLElement | null, x: number, opacity: number, scale = 1) {
			if (!element) return;
			element.style.transform = offset ? `translateX(${x}px) scale(${scale})` : '';
			element.style.opacity = offset ? String(Math.max(0, opacity)) : '';
		}
		move(
			root.querySelector('.headline'),
			offset * (offset > 0 ? 300 : 250),
			1 - away ** 1.5,
			1 - 0.42 * away
		);
		move(root.querySelector('.headline .script'), 0, 1 - away * 2.6);
		for (const [i, row] of root.querySelectorAll<HTMLElement>('[data-flight]').entries()) {
			const column = Number(row.dataset.flight);
			const lag = offset > 0 ? column : 2 - column;
			const depth = Math.min(9, Number(row.dataset.depth ?? i));
			move(row, offset * (430 + lag * 170 + depth * 34), 1 - away * (1.95 + lag * 0.12 + depth * 0.03));
		}
	}

	function drag(position: number) {
		app.travel += position - dragged;
		dragged = position;
		draw(-position);
	}

	// Dieselbe gedämpfte Feder wie im PeriodPager. Bei halber Strecke
	// wechseln die Inhalte, während die Berge durchgehend weiterlaufen.
	async function turn(step: number) {
		if (!root || busy || (step && !canTurn(step))) return;
		busy = true;
		try {
			const saved = await app.finish();
			if (!root.isConnected) return;
			if (!saved || (step && !canTurn(step))) step = 0;
			const goal = Math.sign(step);
			let changed = !step;
			let last = performance.now();
			let speed = 0;
			let position = dragged;
			while (root.isConnected) {
				const now = await new Promise<number>((resolve) => requestAnimationFrame(resolve));
				if (!root.isConnected) break;
				const dt = Math.max(0, Math.min((now - last) / 1000, 1 / 30));
				last = now;
				speed += ((goal - position) * 130 - speed * 2 * Math.sqrt(130) * 0.92) * dt;
				position += speed * dt;
				const done = prefersReducedMotion.current || Math.abs(goal - position) < 0.001;
				if (done) position = goal;
				app.travel += position - dragged;
				dragged = position;
				if (!changed && Math.abs(position) >= 0.5) {
					change(step);
					changed = true;
					await tick();
				}
				draw((changed ? goal : 0) - position);
				if (done) break;
			}
		} finally {
			dragged = 0;
			busy = false;
		}
	}

	function keys(e: KeyboardEvent) {
		if (
			e.defaultPrevented ||
			e.ctrlKey ||
			e.metaKey ||
			e.shiftKey ||
			e.altKey ||
			document.querySelector('dialog[open]') ||
			app.editor
		)
			return;
		if (
			e.target instanceof HTMLElement &&
			e.target.closest('input,textarea,select,[contenteditable]') &&
			!e.target.matches('.composer input:placeholder-shown')
		)
			return;
		if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
			e.preventDefault();
			void turn(e.key === 'ArrowRight' ? 1 : -1);
		}
	}

	function wheel(e: WheelEvent) {
		if (e.ctrlKey || !(e.target instanceof Element) || e.target.closest('dialog,.popover,textarea,select'))
			return;
		const horizontal = Math.abs(e.deltaX) > Math.abs(e.deltaY);
		const delta = (horizontal ? e.deltaX : e.deltaY) * (e.deltaMode ? 40 : 1);
		if (!delta) return;
		clearTimeout(timer);
		timer = setTimeout(() => {
			if (!locked && distance) void turn(Math.abs(distance) > 83 ? Math.sign(distance) : 0);
			locked = false;
			scrolling = false;
			distance = 0;
		}, 155);
		const list = e.target.closest('.scroll');
		if (
			!horizontal &&
			list &&
			(delta > 0 ? list.scrollTop + list.clientHeight < list.scrollHeight - 1 : list.scrollTop > 1)
		)
			scrolling = true;
		if (scrolling) return;
		e.preventDefault();
		if (locked || busy || app.editor) return;
		distance += delta;
		const step = Math.sign(distance);
		if (!canTurn(step)) {
			distance = 0;
			drag(0);
			return;
		}
		if (Math.abs(distance) > 208 || (!horizontal && Math.abs(delta) >= 40)) {
			locked = true;
			void turn(step);
		} else if (!prefersReducedMotion.current) drag(distance / 520);
	}

	function attach(node: HTMLElement) {
		root = node;
		window.addEventListener('keydown', keys);
		node.addEventListener('wheel', wheel, { passive: false });
		return {
			destroy() {
				clearTimeout(timer);
				window.removeEventListener('keydown', keys);
				node.removeEventListener('wheel', wheel);
			}
		};
	}
	return { attach, turn };
}
