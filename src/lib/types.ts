// Gemeinsame Typen (Client + Server)

// ── Auth ──────────────────────────────────────────────────────────────────

/** Öffentliche User-Daten (ohne Hashes). */
export interface AppUser {
	id: string;
	username: string;
	createdAt: number;
	lastLoginAt: number | null;
}

/** Ergebnis des Setups: angelegter (einziges) User. */
export interface SetupResult {
	ok: true;
	user: AppUser;
}

// ── CalDAV-Verbindungen (Multi-Connection pro User) ──────────────────────

/** Anbieter-Typ einer Verbindung — nur für Vorlagen/Hinweise in der Oberfläche. */
export type CalDavProvider =
	| 'generic'
	| 'icloud'
	| 'google'
	| 'nextcloud'
	| 'radicale'
	| 'bailkal'
	| 'fastmail';

/**
 * Rolle einer Verbindung: `primary` ist die Hauptverbindung (Workflows,
 * Fallback-Ziel ohne Standardkalender), `secondary` sind Zusatzverbindungen
 * (iCloud & Co.) — normal les- und schreibbar, aber nie Workflow-Ziel.
 */
export type ConnectionRole = 'primary' | 'secondary';

/** Eine einzelne CalDAV-Verbindung (Credentials + Ziel). */
export interface CalDavSettings {
	url: string;
	username: string;
	password: string;
}

/** Eine gespeicherte Verbindung des Users. */
export interface CalDavConnection extends CalDavSettings {
	id: string;
	name: string;
	role: ConnectionRole;
	provider: CalDavProvider;
}

/** View einer Verbindung ohne Klartext-Passwort. */
export interface ConnectionView {
	id: string;
	name: string;
	url: string;
	username: string;
	hasPassword: boolean;
	role: ConnectionRole;
	provider: CalDavProvider;
}

export interface ConnectionsResponse {
	configured: boolean;
	connections: ConnectionView[];
	/** ID der Hauptverbindung (Workflows, Standard), sonst null. */
	primaryId: string | null;
}

/** Anbieter-Vorlage für das Verbindungsformular (ohne Secrets). */
export interface ProviderPreset {
	id: CalDavProvider;
	label: string;
	url: string;
	usernameLabel: string;
	hint: string;
	/** false = Kalender-Anlage vom Anbieter typischerweise abgelehnt. */
	supportsCalendarCreation: boolean;
}

export interface TestResult {
	ok: boolean;
	error?: string;
	calendars: CalDavCalendar[];
	eventCount: number;
}

export interface CalDavCalendar {
	id: string;
	name: string;
	color: string;
	url: string;
	/** Name der Verbindung, aus der dieser Kalender stammt (Multi-Connection). */
	connectionName?: string;
	/** ID der Verbindung, aus der dieser Kalender stammt. */
	connectionId?: string;
	/** Schreibrechte laut CalDAV-Privileges des Servers (unbekannt ⇒ true). */
	writable?: boolean;
	/** Unterstützte Komponenten, z. B. ['VEVENT','VTODO']. */
	supportedComponents?: string[];
}

// ── Kalender (Sicht, Verwaltung, lokale Präferenzen) ─────────────────────

/**
 * Lokale, benutzergesteuerte Einstellungen zu einem fernen Kalender
 * (serverseitig in users/<id>/calendar-prefs.json, nie im CalDAV-Server).
 */
export interface CalendarPref {
	/** Versteckt ihn in allen Ansichten (Timeline, Archiv, Clients). */
	hidden?: boolean;
	/** Eigene Farbe statt Server-/Palette-Farbe. */
	color?: string;
	/** Schreiben durch Horizont unterbinden (unabhängig von Server-Rechten). */
	writeDisabled?: boolean;
	/** Standardkalender fürs Anlegen neuer Termine/Aufgaben. */
	isDefault?: boolean;
	/** Sortierung in Listen (kleiner = weiter oben). */
	order?: number;
	/** Lokal gemerkter Anzeigename, wenn der Server PROPPATCH auf displayname nicht kann. */
	name?: string;
}

/** Ein Kalender aus CalDAV plus den lokalen Präferenzen — die Sicht aller Clients. */
export interface CalendarView extends CalDavCalendar {
	connectionId: string;
	role: ConnectionRole;
	/** Beschreibbar: Server-Rechte UND kein lokaler Schreibschutz. */
	writable: boolean;
	/** Lokaler Schreibschutz durch den Benutzer. */
	writeDisabled: boolean;
	hidden: boolean;
	isDefault: boolean;
	/** Sortierwert; null = nicht sortiert (hinten, alphabetisch). */
	order: number | null;
	/** Lokale Farbänderung; null = Server-/Palette-Farbe. */
	colorOverride: string | null;
	supportedComponents: string[];
}

/** Antwort auf GET /api/calendars. */
export interface CalendarsResponse {
	configured: boolean;
	calendars: CalendarView[];
	/** Fehler einzelner Verbindungen (Text je Verbindung), blockiert den Rest nicht. */
	errors: string[];
	/** ID der Hauptverbindung. */
	primaryId: string | null;
}

/** Eingabe für POST /api/calendars (Kalender per MKCALENDAR anlegen). */
export interface CalendarCreateInput {
	connectionId: string;
	name: string;
	/** Optionale lokale Farbe (#rrggbb). */
	color?: string;
	/** Zu unterstützende Komponenten; Default ['VEVENT','VTODO']. */
	components?: string[];
}

/** Eingabe für PATCH /api/calendars/<id>. `null` hebt eine lokale Einstellung auf. */
export interface CalendarUpdateInput {
	/** Neuer Anzeigename (PROPPATCH, sonst nur lokal gemerkt). */
	name?: string;
	color?: string | null;
	hidden?: boolean;
	writeDisabled?: boolean;
	isDefault?: boolean;
	order?: number | null;
}

// ── Events ────────────────────────────────────────────────────────────────

/** Wiederholungs-Intervall eines Serientermins (wird als RRULE:FREQ geschrieben). */
export type EventRecurrence = 'daily' | 'weekly' | 'monthly' | 'yearly';

/**
 * Kalender-Termin (VEVENT) in Timeline/Archiv. `kind` fehlt hier immer —
 * nur Aufgaben tragen `kind: 'task'` (siehe TimelineTask). Ein etwaiges
 * `kind: 'event'` wird nie gesendet, ist aber zur Abwehr toleriert.
 */
export interface EventRecord {
	id: string;
	uid: string;
	calendarId: string;
	calendarName: string;
	calendarColor: string;
	summary: string;
	location?: string;
	description?: string;
	startMs: number;
	endMs: number;
	allDay: boolean;
	kind?: 'event';
	/** true = Vorkommen einer Terminserie (RRULE/Serie); false/fehlend = Einzeltermin. */
	recurring?: boolean;
}

/**
 * CalDAV-Aufgabe (VTODO), mitten in der Timeline angezeigt. `kind: 'task'`
 * wird serverseitig immer gesetzt (panels.ts, taskToTimelineItem).
 */
export interface TimelineTask {
	id: string;
	uid: string;
	calendarId: string;
	calendarName: string;
	calendarColor: string;
	summary: string;
	description?: string;
	/** Anker: Fälligkeit (dueMs → dueKey → 0), immer allDay = true. */
	startMs: number;
	endMs: number;
	allDay: boolean;
	kind: 'task';
	/** Erledigt? */
	completed: boolean;
	/** Erledigungs-Zeitpunkt (VTODO COMPLETED, epoch ms); null = nicht gesetzt. */
	completedAt?: number | null;
	/** Kategorie (CalDAV CATEGORIES) + Farbe. */
	category?: string;
	categoryColor?: string;
	/** Fälligkeit (für den Task-Editor). */
	dueKey?: string;
	dueMs?: number;
	/** Fälligkeit liegt in der Vergangenheit und ist offen. */
	overdue?: boolean;
}

/** Ein Timeline-Eintrag: Termin oder Aufgabe — diskriminiert über `kind`. */
export type EventItem = EventRecord | TimelineTask;

/** Type-Guard: Timeline-Eintrag ist eine Aufgabe (VTODO). */
export function isTimelineTask(item: EventItem): item is TimelineTask {
	return item.kind === 'task';
}

export interface DayGroup {
	dayKey: string; // YYYY-MM-DD
	label: string;
	isToday: boolean;
	events: EventItem[];
}

export type PanelId = 'past' | 'now' | 'future';

export interface TimePanel {
	id: PanelId;
	title: string;
	subtitle: string;
	days: DayGroup[];
	eventCount: number;
	defaultOpen: boolean;
}

export interface MainEventsResponse {
	todayKey: string;
	generatedAt: number;
	panels: TimePanel[];
	configured: boolean;
	error?: string;
}

export interface ArchiveMonth {
	/** Tatsächlich gezeigter Monat (YYYY-MM), nach Klemmung in den Archivbereich. */
	monthKey: string;
	/** Tage mit Einträgen, decken das Monats-Raster (inkl. angrenzender Tage) ab. */
	days: DayGroup[];
	/** Anzahl der Einträge innerhalb des Monats. */
	eventCount: number;
	/** Ältester Tag des Archivs (YYYY-MM-DD). */
	rangeStart: string;
	/** Neuester Tag des Archivs (YYYY-MM-DD, inklusiv). */
	rangeEnd: string;
	canPrev: boolean;
	canNext: boolean;
	configured: boolean;
	error?: string;
}

/**
 * Antwort auf GET /api/events?scope=search&q=… — Treffer aus allen sichtbaren
 * Kalendern (Termine und Aufgaben) plus Workflows. Fehler einzelner
 * Verbindungen blockieren die übrigen Treffer nicht (Sampler wie bei main/archiv).
 */
export interface SearchResponse {
	/** Treffer: Termine und Aufgaben (Aufgaben tragen `kind: 'task'`). */
	events: EventItem[];
	workflows: Workflow[];
	/** true = Treffer-Limit erreicht (Kurzfrist-Deckel, siehe panels.ts). */
	truncated?: boolean;
	error?: string;
}

// ── Workflows ─────────────────────────────────────────────────────────────

export interface WorkflowStep {
	id: string;
	title: string;
	done: boolean;
	completedAt: number | null;
}

export interface Workflow {
	id: string;
	title: string;
	notes: string;
	createdAt: number;
	updatedAt: number;
	completedAt: number | null;
	activeStepId: string | null;
	steps: WorkflowStep[];
	progress: number; // 0..1
}

export interface CreateWorkflowInput {
	title: string;
	steps: string[];
}

export interface UpdateWorkflowInput {
	title?: string;
	notes?: string;
}

export interface UpdateStepInput {
	title?: string;
	done?: boolean;
}

// ── Tasks ─────────────────────────────────────────────────────────────────

/** Kategorie-Definition (Name + Farbe), verwaltet pro User. */
export interface TaskCategory {
	name: string; // eindeutig (case-insensitive), 1–40 Zeichen
	color: string; // #rrggbb
}

export interface TaskItem {
	id: string;
	uid: string;
	calendarId: string;
	calendarName: string;
	calendarColor: string;
	summary: string;
	description?: string;
	completed: boolean;
	/** Erledigungs-Zeitpunkt (VTODO COMPLETED, epoch ms); null = erledigt ohne Datum. */
	completedAt?: number | null;
	dueKey?: string; // YYYY-MM-DD (date-only)
	dueMs?: number; // epoch ms (date-time)
	category?: string; // Kategoriename (CalDAV CATEGORIES)
	/** Alt: CalDAV-Priorität (1=hoch … 9=niedrig); nur lesend, durch Kategorien ersetzt. */
	priority?: number;
}

export interface TasksResponse {
	configured: boolean;
	tasks: TaskItem[];
	error?: string;
}

export type TaskDueInput =
	| { kind: 'none' }
	| { kind: 'date'; key: string }
	| { kind: 'time'; ms: number };

export interface TaskUpdateInput {
	summary?: string;
	description?: string;
	completed?: boolean;
	due?: TaskDueInput;
	/** Kategoriename; null = Kategorie entfernen. */
	category?: string | null;
}

export interface TaskCreateInput extends TaskUpdateInput {
	summary: string;
	/** Zielkalender; fehlend = Standardkalender (sonst erster beschreibbarer Kalender). */
	calendarId?: string;
}

// ── Notify (Tasks-Benachrichtigung per Webhook) ────────────────────────────

/** Wie oft automatisch gesendet wird. */
export type NotifyFrequency = 'manual' | 'daily' | 'weekly' | 'interval';

/** Per-User-Webhook-Config (serverseitig; wird nicht an den Client gesendet). */
export interface NotifyConfig {
	/** Veraltet: true ⇔ frequency !== 'manual' (nur noch intern abgeleitet). */
	enabled: boolean;
	frequency: NotifyFrequency;
	time: string; // lokale Uhrzeit HH:MM (für daily/weekly), z. B. "15:00"
	/** Für 'weekly': Wochentag, 0=Mo … 6=So. */
	weekday: number;
	/** Für 'interval': Abstand in Stunden (1–23). */
	intervalHours: number;
	url: string; // Webhook-URL bis zur Task-ID (ohne Token), z. B. http://…/api/hooks/scheduled-task%3A…
	token: string; // Webhook-Token (letztes Pfadsegment der vollständigen URL)
	prompt: string; // Nachrichten-Template: {{body}} = Task-Liste, {{stand}} = Datum/Uhrzeit + Anzahl
	/** Kategoriennamen, die gesendet werden. */
	categories: string[];
}

/** Letzter Lauf des Notify-Jobs (oder eines manuellen Versands). */
export interface NotifyLastRun {
	date: string; // YYYY-MM-DD (lokal)
	/** Dedupe für wöchentliche Läufe: YYYY-MM-DD des Wochen-Montags. */
	weekKey?: string;
	status: 'ok' | 'skipped' | 'error';
	error?: string;
	/** Zeitstempel (ms) des Lauf-Starts; bei 'interval' Basis für den nächsten Lauf. */
	at?: number;
}

/** View für den Client (ohne den rohen Token). */
export interface NotifyConfigView {
	frequency: NotifyFrequency;
	time: string;
	weekday: number;
	intervalHours: number;
	/** Gespeicherte Basis-URL (nicht sensibel, für das Formular zur Bearbeitung). */
	url: string | null;
	hasToken: boolean;
	prompt: string;
	categories: string[];
	lastRun: NotifyLastRun | null;
}

export interface NotifySaveInput {
	frequency: NotifyFrequency;
	time: string;
	/** Wochentag 0=Mo … 6=So (nur für 'weekly' relevant; fehlend: behalten). */
	weekday?: number;
	/** Abstand in Stunden 1–23 (nur für 'interval' relevant; fehlend: behalten). */
	intervalHours?: number;
	/** Leer/fehlend: gespeicherten Wert beibehalten. */
	url?: string;
	token?: string;
	prompt?: string;
	/** Kategoriennamen, die gesendet werden (fehlend: gespeicherte behalten). */
	categories?: string[];
}

/** Ergebnis des manuellen Versands (POST /api/notify/send). */
export interface NotifySendResult {
	ok: boolean;
	/** true = nichts gesendet (keine Verbindung oder keine offenen Tasks). */
	skipped?: boolean;
	status?: number;
	/** optionales Ergebnis des Empfängers (Header x-t3-hook-outcome), z. B. "accepted". */
	outcome?: string;
	error?: string;
}

export interface NotifyTestResult {
	ok: boolean;
	status?: number;
	/** optionales Ergebnis des Empfängers (Header x-t3-hook-outcome), z. B. "accepted". */
	outcome?: string;
	error?: string;
}

// ── API-Token (Maschinen-Auth für /api/*, z. B. externe Tools/MCP) ────────

export interface ApiTokenView {
	hasToken: boolean;
	/** null, wenn kein Token existiert (hasToken false). */
	createdAt: number | null;
	lastUsedAt: number | null;
}

/** Antwort auf POST /api/token — der Klartext-Token wird nur einmal geliefert. */
export interface ApiTokenGenerated {
	token: string;
	createdAt: number;
}

// ── Event-Write ───────────────────────────────────────────────────────────

export interface EventUpdateInput {
	summary: string;
	location?: string;
	description?: string;
	allDay: boolean;
	dayKey?: string;
	endDateKey?: string;
	startMs?: number;
	endMs?: number;
	/**
	 * Serientermin: Beginn (startMs) des Vorkommens, das geändert werden soll
	 * (aus dem Tool/der Ansicht übernehmen). Fehlt er bei einer Serie, wird die
	 * Änderung mit 409 abgelehnt (Voll-Update der Serie wäre mehrdeutig).
	 */
	occurrenceMs?: number;
}

export interface EventCreateInput extends EventUpdateInput {
	/** Zielkalender; fehlend = Standardkalender (sonst erster beschreibbarer Kalender). */
	calendarId?: string;
	/** Wiederholung (RRULE); fehlend = Einzeltermin. */
	recurrence?: EventRecurrence;
}

// ── Calendars ─────────────────────────────────────────────────────────────
// (Kalender-Typen siehe oben: CalDavCalendar, CalendarView, CalendarsResponse)

// ── Server-Info (Headless-Admin: Geräte-Adresse) ─────────────────────────

/** Antwort auf GET /api/server-info — Adresse-Kandidaten für die Admin-Seite. */
export interface ServerInfoResponse {
	/** Adresse, unter der der Browser die Seite erreichbar hat (Host-Header). */
	origin: string;
	/** true = origin ist localhost/127.0.0.1 — für andere Geräte so nicht nutzbar. */
	isLoopback: boolean;
	/** Geräte-taugliche Adressen (UMgebung HORIZONT_SERVER_URL bzw. LAN-IPs). */
	addresses: string[];
}
