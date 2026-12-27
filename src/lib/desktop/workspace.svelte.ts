import { Reminders } from './reminders.svelte';
import { createContext } from 'svelte';
import { toast } from 'svelte-sonner';
import { api } from '$lib/api';
import { todayKey } from '$lib/dates';
import { errMsg } from '$lib/errors';
import type { CalendarView, EventItem, TaskCategory } from '$lib/types';

export class Workspace {
	reminders = new Reminders();
	calendars = $state.raw<CalendarView[]>([]);
	categories = $state.raw<TaskCategory[]>([]);
	hidden = $state<string[]>([]);
	revision = $state(0);
	now = $state(Date.now());
	day = $state(todayKey());
	weekly = $state(false);
	period = $state(1);
	travel = $state(0);
	workflow = $state('');
	editor = $state.raw<{ slot: string; save: () => Promise<boolean> } | null>(null);

	visible = (item: EventItem) => !this.hidden.includes(item.calendarId);

	finish() {
		return this.editor?.save() ?? Promise.resolve(true);
	}

	reportUnsaved() {
		toast.error('Die Änderungen am Eintrag konnten nicht gespeichert werden.');
	}

	async refreshSources() {
		try {
			const { calendars, errors } = await api.calendars();
			this.calendars = calendars;
			this.hidden = this.hidden.filter((id) => calendars.some((c) => c.id === id && !c.hidden));
			if (errors?.length) toast.error(errors.join(' · '));
		} catch (error) {
			toast.error(errMsg(error));
		}
	}

	async refresh(reload = true) {
		if (reload) this.revision++;
		await Promise.all([
			this.refreshSources(),
			api
				.categories()
				.then((r) => {
					this.categories = r.categories;
				})
				.catch((e) => toast.error(errMsg(e)))
		]);
	}

	notify(message: string, undo: () => Promise<unknown>) {
		toast(message, {
			duration: 6000,
			action: {
				label: 'Rückgängig',
				onClick: () => {
					void undo()
						.then(() => this.revision++)
						.catch((e) => toast.error(errMsg(e)));
				}
			}
		});
	}
}

export const [workspace, provideWorkspace] = createContext<Workspace>();
