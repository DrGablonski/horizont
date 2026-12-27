// Client-seitiger API-Zugriff auf die /api-Endpunkte.

import { browser } from '$app/environment';
import { goto } from '$app/navigation';
import type {
	ApiTokenGenerated,
	ApiTokenView,
	ArchiveMonth,
	SearchResponse,
	CalDavProvider,
	CalendarCreateInput,
	CalendarUpdateInput,
	CalendarView,
	CalendarsResponse,
	ConnectionRole,
	ConnectionsResponse,
	CreateWorkflowInput,
	AppUser,
	EventCreateInput,
	EventRecord,
	EventUpdateInput,
	MainEventsResponse,
	SetupResult,
	ServerInfoResponse,
	NotifyConfigView,
	NotifySaveInput,
	NotifySendResult,
	NotifyTestResult,
	ProviderPreset,
	TasksResponse,
	TaskCategory,
	TaskCreateInput,
	TaskItem,
	TaskUpdateInput,
	TestResult,
	UpdateStepInput,
	UpdateWorkflowInput,
	Workflow
} from './types';

/** Fehler mit HTTP-Status, damit Aufrufer zwischen 401/403/409 … unterscheiden können. */
export class ApiError extends Error {
	constructor(
		message: string,
		public status: number
	) {
		super(message);
		this.name = 'ApiError';
	}
}

async function req<T>(path: string, init?: RequestInit): Promise<T> {
	const res = await fetch(path, {
		...init,
		headers: {
			// Content-Type nur bei vorhandenem Body (GET ohne Body soll ihn nicht tragen).
			...(init?.body ? { 'Content-Type': 'application/json' } : {}),
			...(init?.headers as Record<string, string> | undefined)
		}
	});
	if (!res.ok) {
		let msg = `HTTP ${res.status}`;
		try {
			const body = (await res.json()) as { error?: string };
			if (body && body.error) msg = body.error;
		} catch {
			/* body war kein JSON */
		}
		// Abgelaufene/ungültige Session: direkt zurück zum Login (außer wir sind schon dort).
		if (res.status === 401 && browser && window.location.pathname !== '/login') {
			void goto('/login', { replaceState: true });
		}
		throw new ApiError(msg, res.status);
	}
	return (await res.json()) as T;
}

export interface LoginInput {
	username: string;
	password: string;
}

export interface SetupInput {
	username: string;
	password: string;
}

export interface ConnectionInput {
	id?: string;
	name?: string;
	url: string;
	username: string;
	password?: string;
	provider?: CalDavProvider;
	role?: ConnectionRole;
}

export const api = {
	// Auth
	login: (input: LoginInput) =>
		req<{ ok: true; user: AppUser }>('/api/auth/login', {
			method: 'POST',
			body: JSON.stringify(input)
		}),
	logout: () => req<{ ok: true }>('/api/auth/logout', { method: 'POST' }),
	// Der Endpunkt liefert `{ user }` — hier wird der User entpackt.
	me: async () => {
		const data = await req<{ user: AppUser }>('/api/auth/me');
		return data.user;
	},
	setup: (input: SetupInput) => req<SetupResult>('/api/auth/setup', { method: 'POST', body: JSON.stringify(input) }),

	// Server-Info (Headless-Admin: Geräte-taugliche Adresse + QR-Code)
	serverInfo: () => req<ServerInfoResponse>('/api/server-info'),

	// Verbindungen (der CalDAV-Zugang des Users)
	connections: () => req<ConnectionsResponse>('/api/settings'),
	// Anbieter-Vorlagen für das Verbindungsformular (statisch, ohne Secrets)
	providerPresets: () => req<{ presets: ProviderPreset[] }>('/api/settings/presets'),
	createConnection: (input: Omit<ConnectionInput, 'id'>) =>
		req<ConnectionsResponse>('/api/settings', { method: 'POST', body: JSON.stringify(input) }),
	updateConnection: (
		id: string,
		input: {
			name?: string;
			url?: string;
			username?: string;
			password?: string;
			provider?: CalDavProvider;
			role?: ConnectionRole;
		}
	) =>
		req<ConnectionsResponse>('/api/settings', {
			method: 'PATCH',
			body: JSON.stringify({ id, ...input })
		}),
	// Verbindung zur Hauptverbindung machen (Workflows, Standardziele)
	setPrimaryConnection: (id: string) =>
		req<ConnectionsResponse>('/api/settings', {
			method: 'PATCH',
			body: JSON.stringify({ id, role: 'primary' })
		}),
	deleteConnection: (id: string) =>
		req<ConnectionsResponse>('/api/settings', { method: 'DELETE', body: JSON.stringify({ id }) }),
	testConnection: (input?: { id?: string; url?: string; username?: string; password?: string }) =>
		req<TestResult>('/api/settings/test', { method: 'POST', body: JSON.stringify(input ?? {}) }),

	// Events
	mainEvents: () => req<MainEventsResponse>('/api/events?scope=main'),
	calendarMonth: (month: string) =>
		req<ArchiveMonth>(`/api/events?scope=month&monat=${encodeURIComponent(month)}`),
	search: (term: string) => req<SearchResponse>(`/api/events?scope=search&q=${encodeURIComponent(term)}`),
	// Monat = YYYY-MM; null → neuester Archiv-Monat
	archiveMonth: (monthKey: string | null) =>
		req<ArchiveMonth>(
			`/api/events?scope=archive${monthKey ? `&monat=${encodeURIComponent(monthKey)}` : ''}`
		),

	// Workflows
	workflows: () => req<Workflow[]>('/api/workflows'),
	workflow: (id: string) => req<Workflow>(`/api/workflows/${encodeURIComponent(id)}`),
	createWorkflow: (input: CreateWorkflowInput) =>
		req<Workflow>('/api/workflows', { method: 'POST', body: JSON.stringify(input) }),
	updateWorkflow: (id: string, input: UpdateWorkflowInput) =>
		req<Workflow>(`/api/workflows/${encodeURIComponent(id)}`, {
			method: 'PATCH',
			body: JSON.stringify(input)
		}),
	deleteWorkflow: (id: string) =>
		req<{ ok: true }>(`/api/workflows/${encodeURIComponent(id)}`, { method: 'DELETE' }),
	addStep: (id: string, title: string) =>
		req<Workflow>(`/api/workflows/${encodeURIComponent(id)}/steps`, {
			method: 'POST',
			body: JSON.stringify({ title })
		}),
	updateStep: (id: string, stepId: string, input: UpdateStepInput) =>
		req<Workflow>(
			`/api/workflows/${encodeURIComponent(id)}/steps/${encodeURIComponent(stepId)}`,
			{ method: 'PATCH', body: JSON.stringify(input) }
		),
	deleteStep: (id: string, stepId: string) =>
		req<Workflow>(
			`/api/workflows/${encodeURIComponent(id)}/steps/${encodeURIComponent(stepId)}`,
			{ method: 'DELETE' }
		),
	resetWorkflow: (id: string) =>
		req<Workflow>(`/api/workflows/${encodeURIComponent(id)}/reset`, { method: 'POST' }),

	// Kalender
	calendars: () => req<CalendarsResponse>('/api/calendars'),
	calendarsVisible: () => req<CalendarsResponse>('/api/calendars?sichtbar=1'),
	createCalendar: (input: CalendarCreateInput) =>
		req<CalendarView>('/api/calendars', { method: 'POST', body: JSON.stringify(input) }),
	updateCalendar: (id: string, patch: CalendarUpdateInput) =>
		req<CalendarView>(`/api/calendars/${encodeURIComponent(id)}`, {
			method: 'PATCH',
			body: JSON.stringify(patch)
		}),
	// name = Löschbestätigung, muss exakt zum Kalendernamen passen
	deleteCalendar: (id: string, name: string) =>
		req<{ ok: true }>(`/api/calendars/${encodeURIComponent(id)}`, {
			method: 'DELETE',
			body: JSON.stringify({ name })
		}),

	// Event-CRUD
	createEvent: (input: EventCreateInput) =>
		req<EventRecord>('/api/events', { method: 'POST', body: JSON.stringify(input) }),
	updateEvent: (calendarId: string, uid: string, input: EventUpdateInput) =>
		req<EventRecord>(`/api/events/${encodeURIComponent(calendarId)}/${encodeURIComponent(uid)}`, {
			method: 'PATCH',
			body: JSON.stringify(input)
		}),
	deleteEvent: (calendarId: string, uid: string) =>
		req<{ ok: true }>(`/api/events/${encodeURIComponent(calendarId)}/${encodeURIComponent(uid)}`, {
			method: 'DELETE'
		}),

	// Tasks
	tasks: () => req<TasksResponse>('/api/tasks'),
	createTask: (input: TaskCreateInput) =>
		req<TaskItem>('/api/tasks', { method: 'POST', body: JSON.stringify(input) }),
	updateTask: (calendarId: string, uid: string, input: TaskUpdateInput) =>
		req<TaskItem>(`/api/tasks/${encodeURIComponent(calendarId)}/${encodeURIComponent(uid)}`, {
			method: 'PATCH',
			body: JSON.stringify(input)
		}),
	deleteTask: (calendarId: string, uid: string) =>
		req<{ ok: true }>(`/api/tasks/${encodeURIComponent(calendarId)}/${encodeURIComponent(uid)}`, {
			method: 'DELETE'
		}),

	// Task-Kategorien (Name + Farbe)
	categories: () => req<{ categories: TaskCategory[] }>('/api/categories'),
	saveCategories: (categories: TaskCategory[]) =>
		req<{ categories: TaskCategory[] }>('/api/categories', {
			method: 'POST',
			body: JSON.stringify({ categories })
		}),

	// API-Token (Maschinen-Auth für /api/*, z. B. externe Tools)
	apiToken: () => req<ApiTokenView>('/api/token'),
	generateApiToken: () => req<ApiTokenGenerated>('/api/token', { method: 'POST' }),
	revokeApiToken: () => req<{ ok: true }>('/api/token', { method: 'DELETE' }),

	// Benachrichtigung (Webhook, automatisiert oder manuell)
	notify: () => req<NotifyConfigView>('/api/notify'),
	saveNotify: (input: NotifySaveInput) =>
		req<NotifyConfigView>('/api/notify', { method: 'POST', body: JSON.stringify(input) }),
	testNotify: (input?: { url?: string; token?: string; prompt?: string }) =>
		req<NotifyTestResult>('/api/notify/test', { method: 'POST', body: JSON.stringify(input ?? {}) }),
	sendNotify: () => req<NotifySendResult>('/api/notify/send', { method: 'POST' })
};
