import { api } from '$lib/api';
import { timeShort, todayKey } from '$lib/dates';

// Nur bei erteilter Berechtigung und geöffnetem Fenster, getrennt je Konto.
export class Reminders {
	enabled = $state(false);
	events = $state(true);
	minutes = $state(10);
	agenda = $state(false);
	overdue = $state(false);
	at = $state('08:00');
	private key = '';
	private last = 0;
	private sent = new Set<string>();

	load(user: string) {
		this.key = `horizont-mitteilungen-${user}`;
		const settings = new URLSearchParams(localStorage.getItem(this.key) ?? '');
		this.enabled = settings.get('enabled') === 'true';
		this.events = settings.get('events') !== 'false';
		this.minutes = Number(settings.get('minutes') ?? 10);
		this.agenda = settings.get('agenda') === 'true';
		this.overdue = settings.get('overdue') === 'true';
		this.at = settings.get('at') || '08:00';
		this.sent.clear();
		this.last = Date.now();
	}

	store() {
		if (!this.key) return;
		localStorage.setItem(
			this.key,
			new URLSearchParams({
				enabled: String(this.enabled),
				events: String(this.events),
				minutes: String(this.minutes),
				agenda: String(this.agenda),
				overdue: String(this.overdue),
				at: this.at
			}).toString()
		);
	}

	async check() {
		if (!this.enabled || typeof Notification === 'undefined' || Notification.permission !== 'granted') return;
		const now = Date.now();
		const last = this.last;
		const user = this.key;
		const data = await api.mainEvents();
		if (user !== this.key || !this.enabled) return;
		this.last = now;
		const items = data.panels.flatMap((p) => p.days.flatMap((d) => d.events));
		const notify = (key: string, title: string, body: string) => {
			if (this.sent.has(key)) return;
			new Notification(title, { body, tag: key, silent: true, icon: '/horizont-mac.png' });
			this.sent.add(key);
		};
		if (this.events)
			for (const item of items) {
				if (item.kind === 'task' || item.allDay || item.startMs < now) continue;
				const alarm = item.startMs - this.minutes * 60000;
				if (alarm > last && alarm <= now) notify(item.id + alarm, item.summary, timeShort(item.startMs));
			}
		const daily = new Date(`${todayKey()}T${this.at}`).getTime();
		if (daily > last && daily <= now) {
			const events = items.filter(
				(i) =>
					i.kind !== 'task' && i.startMs <= new Date(`${todayKey()}T23:59:59`).getTime() && i.endMs >= daily
			);
			const late = items.filter((i) => i.kind === 'task' && i.overdue && !i.completed);
			if (this.agenda)
				notify(
					`plan${daily}`,
					'Tagesplan',
					events.length +
						' Termine · ' +
						items.filter((i) => i.kind === 'task' && !i.completed).length +
						' offene Aufgaben'
				);
			if (this.overdue && late.length)
				notify(`frist${daily}`, 'Überfällige Aufgaben', late.map((i) => i.summary).join(', '));
		}
	}
}
