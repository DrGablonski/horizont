#!/usr/bin/env node
// MCP-Server für den selbst gehosteten Horizont-Kalender (stdio-Transport).
//
// Spricht die /api-Endpunkte von Horizont mit dem per-User API-Token
// (Horizont → Einstellungen → „API-Token (für externe Zugriffe)“ → Erzeugen).
//
// Konfiguration (Umgebungsvariablen):
//   HORIZONT_URL    Horizont-Instanz, z. B. http://localhost:8917
//                   (Default: http://localhost:8917)
//   HORIZONT_TOKEN  API-Token (hz_…). Falls nicht gesetzt, wird gelesen:
//                   ~/.config/horizont/token  (Datei, eine Zeile)
//
// Schreibzugriffe ohne calendarId landen im Standardkalender (isDefault) —
// Destruktive Aktionen (delete_*) verlangen confirm=true.

import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const BASE_URL = (process.env.HORIZONT_URL || "http://localhost:8917").replace(/\/+$/, "");
const TOKEN_FILE = process.env.HORIZONT_TOKEN_FILE
  ?? path.join(os.homedir(), ".config", "horizont", "token");

function getToken() {
  const fromEnv = process.env.HORIZONT_TOKEN?.trim();
  if (fromEnv) return fromEnv;
  try {
    const fromFile = fs.readFileSync(TOKEN_FILE, "utf8").trim();
    if (fromFile) return fromFile;
  } catch {
    // Datei nicht vorhanden — Fehlermeldung kommt in api()
  }
  return null;
}

class ApiError extends Error {
  constructor(status, message) {
    super(message);
    this.name = "ApiError";
    this.status = status;
  }
}

/** GET/POST/PATCH/DELETE gegen die Horizont-API; wirft ApiError bei Fehlantwort. */
async function api(method, urlPath, body) {
  const token = getToken();
  if (!token) {
    throw new ApiError(
      0,
      `Kein API-Token konfiguriert. Token erzeugen in Horizont → Einstellungen → „API-Token (für externe Zugriffe)“, ` +
        `und entweder die Umgebungsvariable HORIZONT_TOKEN setzen oder in ${TOKEN_FILE} schreiben (Datei: 600).`
    );
  }
  let res;
  try {
    res = await fetch(BASE_URL + urlPath, {
      method,
      headers: {
        Authorization: `Bearer ${token}`,
        ...(body !== undefined ? { "Content-Type": "application/json" } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    throw new ApiError(0, `Horizont unter ${BASE_URL} nicht erreichbar: ${e.message}`);
  }
  const text = await res.text();
  let data = null;
  try {
    data = JSON.parse(text);
  } catch {
    // nicht-JSON-Antwort
  }
  if (!res.ok) {
    const msg =
      data?.error || data?.message || `HTTP ${res.status} ${res.statusText}`.trim();
    throw new ApiError(res.status, msg);
  }
  return data;
}

// ── Formatierung (kompakt, token-sparend für LLM-Context) ──────────────────

function localISO(ms) {
  if (!ms) return undefined;
  const d = new Date(ms);
  const p = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}

/**
 * Aufgabenfelder, identisch für das Tool tasks und alle events-Ansichten.
 * Es wird nur übernommen, was das Backend liefert (overdue z. B. nur in scope=main).
 */
function taskFields(t) {
  const o = { completed: t.completed };
  if (t.dueMs) o.due = localISO(t.dueMs);
  else if (t.dueKey) o.due = t.dueKey;
  if (t.overdue !== undefined) o.overdue = t.overdue;
  if (t.category) o.category = t.category;
  return o;
}

/** Timeline-Eintrag kompakt: Termin oder Aufgabe (kind=task). */
function compactEvent(e) {
  const o = {
    uid: e.uid,
    calendarId: e.calendarId,
    calendarName: e.calendarName,
    summary: e.summary,
    allDay: e.allDay,
    start: localISO(e.startMs),
    end: localISO(e.endMs),
    startMs: e.startMs,
    endMs: e.endMs,
  };
  if (e.recurring) o.recurring = true;
  if (e.location) o.location = e.location;
  if (e.description) o.description = e.description;
  if (e.kind === "task") Object.assign(o, { kind: "task" }, taskFields(e));
  return o;
}

function compactDay(day) {
  return {
    day: day.dayKey,
    isToday: day.isToday,
    events: day.events.map(compactEvent),
  };
}

function compactTask(t) {
  const o = {
    uid: t.uid,
    calendarId: t.calendarId,
    calendarName: t.calendarName,
    summary: t.summary,
    ...taskFields(t),
  };
  if (t.description) o.description = t.description;
  if (!t.category && t.priority != null) o.priority = t.priority; // Altbestand (Kategorie-Fallback)
  return o;
}

function compactWorkflow(w) {
  const steps = (w.steps ?? []).map((s) => ({
    id: s.id,
    title: s.title,
    done: s.done,
  }));
  const done = steps.filter((s) => s.done).length;
  return {
    id: w.id,
    title: w.title,
    progress: w.progress,
    done,
    total: steps.length,
    activeStep: steps.find((s) => s.id === w.activeStepId) ?? null,
    nextStep: steps.find((s) => !s.done) ?? null,
    completedAt: w.completedAt ?? undefined,
  };
}

function compactWorkflowDetail(w) {
  return {
    ...compactWorkflow(w),
    notes: w.notes || undefined,
    steps: (w.steps ?? []).map((s) => ({ id: s.id, title: s.title, done: s.done })),
  };
}

// ── Server + Tool-Registrierung ────────────────────────────────────────────

const server = new McpServer(
  { name: "horizont", version: "0.2.0" },
  {
    instructions:
      "MCP-Tools für den selbst gehosteten Horizont-Kalender (CalDAV-Backend). " +
      "Termine/Tasks: calendarId optional — fehlt sie, wird der Standardkalender benutzt " +
      "(Kalenderliste: Tool calendars, Feld isDefault; Verbindungen: Tool connections). " +
      "Termin mit Uhrzeit: allDay=false + startMs/endMs (Unix epoch ms). " +
      "Ganztägiger Termin: allDay=true + dayKey (YYYY-MM-DD), bei mehr-tägigen Terminen zusätzlich endDateKey (inklusive). " +
      "Wiederholung beim Anlegen: recurrence=daily|weekly|monthly|yearly (Ergebnis trägt recurring=true). " +
      "update_event ist ein Voll-Update: alle Felder des Termins mitsenden (z. B. aus events übernehmen). " +
      "Serientermin ändern: occurrenceMs = startMs des Vorkommens, das geändert wird (ohne ihn lehnt der Server Serien-Änderungen ab, 409). " +
      "events: scope=main|archive|month|search — month=beliebiger Monat (monat=YYYY-MM), search=Volltextsuche über Termine, Aufgaben und Workflows (q, min. 2 Zeichen). " +
      "Destruktive Aktionen (delete_event/task/calendar/workflow/workflow_step) brauchen confirm=true — vorher den User fragen. " +
      "Kalender verwalten: create_calendar/update_calendar/delete_calendar (Umbenennen, Farbe, Ausblenden, Schreibschutz, Standard). " +
      "Workflows sind sequenzielle Aufgaben-Checklisten (Fokus-Modus), unabhängig vom CalDAV-Backend.",
  }
);

/** Tool registrieren und Handler-Ergebnis/Fehler einheitlich verpacken. */
function makeTool(name, def, handler) {
  server.registerTool(name, def, async (args) => {
    try {
      const data = await handler(args);
      const text = typeof data === "string" ? data : JSON.stringify(data);
      return { content: [{ type: "text", text }] };
    } catch (e) {
      const text =
        e instanceof ApiError ? `Horizont-Fehler: ${e.message}` : `Unerwarteter Fehler: ${e.message}`;
      return { content: [{ type: "text", text }], isError: true };
    }
  });
}

/**
 * Tor für destruktive Aktionen: ohne confirm=true wird abgelehnt, damit das
 * LLM den User zuerst fragt, bevor etwas endgültig verschwindet.
 */
function requireConfirm(a, what) {
  if (a?.confirm !== true) {
    throw new ApiError(
      400,
      `Destruktive Aktion (${what}): bitte zuerst den User fragen und dann mit confirm=true erneut aufrufen.`
    );
  }
}

// ── Status ─────────────────────────────────────────────────────────────────

makeTool(
  "check_connection",
  {
    title: "Verbindung prüfen",
    description:
      "Prüft HORIZONT_URL + API-Token (GET /api/auth/me) und zeigt den User, ob CalDAV konfiguriert ist und welche Kalender vorhanden sind.",
  },
  async () => {
    const { user } = await api("GET", "/api/auth/me");
    const cal = await api("GET", "/api/calendars");
    return {
      url: BASE_URL,
      user: user?.username,
      configured: cal?.configured,
      calendars: (cal?.calendars ?? []).map((c) => c.name),
    };
  }
);

// ── Kalender ───────────────────────────────────────────────────────────────

/** Kalender-Ansicht kompakt (calendarId statt id, nur relevante Felder). */
function compactCalendarView(c) {
  const o = {
    calendarId: c.id,
    name: c.name,
    color: c.color,
    connection: c.connectionName,
    connectionId: c.connectionId,
    writable: c.writable,
    isDefault: c.isDefault,
  };
  if (c.hidden) o.hidden = true;
  if (c.writeDisabled) o.writeDisabled = true;
  if (c.supportedComponents) o.components = c.supportedComponents;
  return o;
}

makeTool(
  "calendars",
  {
    title: "Kalender auflisten",
    description:
      "Alle CalDAV-Kalender des Users auflisten (calendarId, name, Verbindung, isDefault, writable, Komponenten). " +
      "Die calendarId ist die calendarId für Termine und Tasks (optional — fehlt sie, gilt der Standardkalender isDefault=true).",
  },
  async (args) => {
    const data = await api("GET", "/api/calendars");
    if (data.error) throw new ApiError(502, data.error);
    if (!data.configured) {
      return { configured: false, calendars: [], hint: "Keine CalDAV-Verbindung konfiguriert (Horizont → Einstellungen)." };
    }
    return {
      configured: true,
      calendars: (data.calendars ?? []).map(compactCalendarView),
      ...(data.errors?.length ? { errors: data.errors } : {}),
    };
  }
);

makeTool(
  "connections",
  {
    title: "Verbindungen auflisten",
    description:
      "CalDAV-Verbindungen auflisten (connectionId, name, URL, Provider, Rolle, hasPassword). " +
      "Die connectionId wird für create_calendar gebraucht; primaryId = Hauptverbindung.",
  },
  async () => {
    const data = await api("GET", "/api/settings");
    return {
      configured: data?.configured ?? false,
      primaryId: data?.primaryId ?? null,
      connections: (data?.connections ?? []).map((c) => ({
        connectionId: c.id,
        name: c.name,
        url: c.url,
        provider: c.provider,
        role: c.role,
        username: c.username,
        hasPassword: c.hasPassword,
      })),
    };
  }
);

makeTool(
  "create_calendar",
  {
    title: "Kalender anlegen",
    description:
      "Neuen CalDAV-Kalender per MKCALENDAR auf einer Verbindung anlegen. connectionId kommt aus dem Tool connections; " +
      "name ist Pflicht, color (#rrggbb) und components (z. B. ['VEVENT']) optional.",
    inputSchema: {
      connectionId: z.string().describe("Verbindungs-ID (aus dem Tool connections)."),
      name: z.string().describe("Name des neuen Kalenders."),
      color: z.string().optional().describe("Lokale Farbe #rrggbb (optional)."),
      components: z.array(z.string()).optional().describe("Komponenten, z. B. ['VEVENT','VTODO'] (Default: beide)."),
    },
  },
  async (a) => {
    const body = { connectionId: a.connectionId, name: a.name };
    if (a.color !== undefined) body.color = a.color;
    if (a.components !== undefined) body.components = a.components;
    return compactCalendarView(await api("POST", "/api/calendars", body));
  }
);

makeTool(
  "update_calendar",
  {
    title: "Kalender bearbeiten",
    description:
      "Kalender ändern: name, color (#rrggbb; clearColor=true hebt die Farbe auf), hidden (ausblenden), " +
      "writeDisabled (Schreibschutz), isDefault (als Standardkalender setzen/aufheben), order (Sortierwert).",
    inputSchema: {
      calendarId: z.string(),
      name: z.string().optional().describe("Neuer Anzeigename."),
      color: z.string().optional().describe("Neue Farbe #rrggbb."),
      clearColor: z.boolean().optional().describe("true = lokale Farbe aufheben."),
      hidden: z.boolean().optional().describe("true = in den Ansichten ausblenden."),
      writeDisabled: z.boolean().optional().describe("true = Schreibschutz (schreibgeschützt)."),
      isDefault: z.boolean().optional().describe("true = als Standardkalender setzen."),
      order: z.number().optional().describe("Sortierwert (kleiner = weiter vorne)."),
    },
  },
  async (a) => {
    const body = {};
    if (a.name !== undefined) body.name = a.name;
    if (a.color !== undefined) body.color = a.color;
    if (a.clearColor) body.color = null;
    if (a.hidden !== undefined) body.hidden = a.hidden;
    if (a.writeDisabled !== undefined) body.writeDisabled = a.writeDisabled;
    if (a.isDefault !== undefined) body.isDefault = a.isDefault;
    if (a.order !== undefined) body.order = a.order;
    return compactCalendarView(
      await api("PATCH", `/api/calendars/${encodeURIComponent(a.calendarId)}`, body)
    );
  }
);

makeTool(
  "delete_calendar",
  {
    title: "Kalender löschen",
    description:
      "Kalender inkl. aller Termine/Aufgaben löschen. Benötigt confirm=true und name = exakter Kalendername " +
      "(Server-Bestätigung). Geschützt: interner Workflow-Kalender und der letzte beschreibbare Kalender der Hauptverbindung.",
    inputSchema: {
      calendarId: z.string(),
      name: z.string().describe("Exakter Kalendername (aus dem Tool calendars)."),
      confirm: z.boolean().optional().describe("true = mit dem User bestätigt."),
    },
  },
  async (a) => {
    requireConfirm(a, "delete_calendar");
    return api("DELETE", `/api/calendars/${encodeURIComponent(a.calendarId)}`, { name: a.name });
  }
);

// ── Termine ────────────────────────────────────────────────────────────────

makeTool(
  "events",
  {
    title: "Termine lesen",
    description:
      'Termine lesen. Die Listen enthalten auch Aufgaben: kind="task" mit completed, due, category ' +
      'und overdue (soweit geliefert); Einträge ohne kind sind Termine. scope="main" = Hauptansicht: Vergangenheit (14 Tage), Jetzt (heute + 2), Zukunft (30 Tage). ' +
      'scope="month" = frei navigierbarer Monat (monat=YYYY-MM; fehlt = aktueller Monat; Format wie Archiv, canPrev/canNext zum Blättern). ' +
      'scope="archive" = Monatsansicht bis 365 Tage zurück (monat=YYYY-MM; fehlt = neuester Archiv-Monat). ' +
      'scope="search" = Volltextsuche über Termine, Aufgaben und Workflows (q, mindestens 2 Zeichen).',
    inputSchema: {
      scope: z.enum(["main", "archive", "month", "search"]).default("main"),
      monat: z.string().optional().describe("YYYY-MM, nur bei scope=archive/month."),
      q: z.string().optional().describe("Suchbegriff (mindestens 2 Zeichen), nur bei scope=search."),
    },
  },
  async ({ scope, monat, q }) => {
    if (scope === "search") {
      const query = (q ?? "").trim();
      if (query.length < 2) {
        return {
          query,
          events: [],
          workflows: [],
          hint: "Suchbegriff zu kurz — mindestens 2 Zeichen angeben.",
        };
      }
      const data = await api("GET", `/api/events?scope=search&q=${encodeURIComponent(query)}`);
      return {
        query,
        events: (data.events ?? []).map(compactEvent),
        workflows: (data.workflows ?? []).map(compactWorkflow),
        truncated: data.truncated ?? false,
        ...(data.error ? { error: data.error } : {}),
      };
    }
    if (scope === "month" || scope === "archive") {
      const qs =
        scope === "archive"
          ? `?scope=archive${monat ? `&monat=${encodeURIComponent(monat)}` : ""}`
          : `?scope=month${monat ? `&monat=${encodeURIComponent(monat)}` : ""}`;
      const data = await api("GET", "/api/events" + qs);
      if (data.error) throw new ApiError(502, data.error);
      return {
        monthKey: data.monthKey,
        eventCount: data.eventCount,
        rangeStart: data.rangeStart,
        rangeEnd: data.rangeEnd,
        canPrev: data.canPrev,
        canNext: data.canNext,
        days: (data.days ?? []).filter((d) => d.events?.length).map(compactDay),
      };
    }
    const data = await api("GET", "/api/events?scope=main");
    if (data.error) throw new ApiError(502, data.error);
    const days = [];
    for (const panel of data.panels ?? []) {
      for (const day of panel.days ?? []) {
        if (!day.events?.length) continue;
        const c = compactDay(day);
        c.panel = panel.id;
        days.push(c);
      }
    }
    return { todayKey: data.todayKey, days };
  }
);

makeTool(
  "create_event",
  {
    title: "Termin anlegen",
    description:
      "Neuen Termin in einem CalDAV-Kalender anlegen. calendarId ist optional — fehlt sie, landet der Termin im " +
      "Standardkalender (isDefault, siehe Tool calendars). Wiederholung: recurrence=daily|weekly|monthly|yearly " +
      "(Ergebnis trägt recurring=true). Termin mit Uhrzeit: allDay=false + startMs/endMs (Unix epoch ms). " +
      "Ganztägig: allDay=true + dayKey (YYYY-MM-DD), bei mehr-tägigen Terminen zusätzlich endDateKey (letzter Tag, inklusive).",
    inputSchema: {
      calendarId: z.string().optional().describe("Kalender-ID (aus calendars); fehlt = Standardkalender."),
      summary: z.string().describe("Titel des Termins."),
      allDay: z.boolean().describe("true = ganztägig, false = Termin mit Uhrzeit."),
      dayKey: z.string().optional().describe("Erster Tag, YYYY-MM-DD (allDay=true)."),
      endDateKey: z.string().optional().describe("Letzter Tag, YYYY-MM-DD, inklusive (allDay=true, mehr-tägig)."),
      startMs: z.number().optional().describe("Unix epoch ms (allDay=false)."),
      endMs: z.number().optional().describe("Unix epoch ms (allDay=false)."),
      recurrence: z.enum(["daily", "weekly", "monthly", "yearly"]).optional()
        .describe("Wiederholung als Serie (daily/weekly/monthly/yearly)."),
      location: z.string().optional().describe("Ort."),
      description: z.string().optional().describe("Beschreibung/Notizen."),
    },
  },
  async (a) => {
    const body = { summary: a.summary, allDay: a.allDay };
    if (a.calendarId !== undefined) body.calendarId = a.calendarId;
    for (const k of ["dayKey", "endDateKey", "startMs", "endMs", "recurrence", "location", "description"]) {
      if (a[k] !== undefined) body[k] = a[k];
    }
    return api("POST", "/api/events", body);
  }
);

makeTool(
  "update_event",
  {
    title: "Termin bearbeiten",
    description:
      "Bestehenden Termin ändern (Voll-Update — alle Felder mitsenden, z. B. aus dem Tool events übernehmen). " +
      "calendarId + uid des Termins (aus events). Vorkommen einer Serie (recurring=true) ändern: " +
      "occurrenceMs = startMs genau dieses Vorkommens setzen, sonst lehnt der Server ab (409).",
    inputSchema: {
      calendarId: z.string(),
      uid: z.string().describe("iCal-UID des Termins (aus events)."),
      summary: z.string(),
      allDay: z.boolean(),
      dayKey: z.string().optional(),
      endDateKey: z.string().optional(),
      startMs: z.number().optional(),
      endMs: z.number().optional(),
      occurrenceMs: z.number().optional()
        .describe("Bei Serien: startMs des Vorkommens, das geändert wird (aus events, recurring-Eintrag)."),
      location: z.string().optional(),
      description: z.string().optional(),
    },
  },
  async (a) => {
    const body = {
      summary: a.summary,
      allDay: a.allDay,
    };
    for (const k of ["dayKey", "endDateKey", "startMs", "endMs", "occurrenceMs", "location", "description"]) {
      if (a[k] !== undefined) body[k] = a[k];
    }
    return api(
      "PATCH",
      `/api/events/${encodeURIComponent(a.calendarId)}/${encodeURIComponent(a.uid)}`,
      body
    );
  }
);

makeTool(
  "delete_event",
  {
    title: "Termin löschen",
    description:
      "Bestehenden Termin löschen (calendarId + uid aus dem Tool events). Benötigt confirm=true — vorher den User fragen. " +
      "Serientermin (recurring=true): das Löschen trifft die komplette Serie, einzelne Vorkommen nicht.",
    inputSchema: {
      calendarId: z.string(),
      uid: z.string(),
      confirm: z.boolean().optional().describe("true = mit dem User bestätigt."),
    },
  },
  async (a) => {
    requireConfirm(a, "delete_event");
    return api("DELETE", `/api/events/${encodeURIComponent(a.calendarId)}/${encodeURIComponent(a.uid)}`);
  }
);

// ── Tasks ──────────────────────────────────────────────────────────────────

makeTool(
  "categories",
  {
    title: "Task-Kategorien auflisten",
    description:
      "Vom User verwaltete Aufgaben-Kategorien (Name + Farbe) auflisten — Namen für create_task/update_task.",
    inputSchema: {},
  },
  async () => {
    const data = await api("GET", "/api/categories");
    if (data.error) throw new ApiError(502, data.error);
    return { categories: data.categories ?? [] };
  }
);

makeTool(
  "tasks",
  {
    title: "Tasks auflisten",
    description:
      "VTODO-Tasks auflisten. Standardmäßig nur offene Tasks; includeCompleted=true zeigt auch erledigte.",
    inputSchema: {
      includeCompleted: z.boolean().default(false).describe("Erledigte Tasks mit anzeigen."),
    },
  },
  async ({ includeCompleted }) => {
    const data = await api("GET", "/api/tasks");
    if (data.error) throw new ApiError(502, data.error);
    const tasks = (data.tasks ?? []).filter((t) => includeCompleted || !t.completed).map(compactTask);
    return { configured: data.configured, count: tasks.length, tasks };
  }
);

makeTool(
  "create_task",
  {
    title: "Task anlegen",
    description:
      "Neue Aufgabe (VTODO) in einem CalDAV-Kalender anlegen. calendarId ist optional — fehlt sie, landet die " +
      "Aufgabe im Standardkalender (isDefault, siehe Tool calendars). Ohne dueDate/dueMs ist sie heute fällig.",
    inputSchema: {
      calendarId: z.string().optional().describe("Kalender-ID (aus calendars); fehlt = Standardkalender."),
      summary: z.string().describe("Titel der Aufgabe."),
      description: z.string().optional(),
      dueDate: z.string().optional().describe("Fälligkeitsdatum ohne Uhrzeit, YYYY-MM-DD."),
      dueMs: z.number().optional().describe("Fälligkeit mit Uhrzeit, Unix epoch ms."),
      category: z.string().optional()
        .describe("Kategoriename (vorher über das Tool categories holen), z. B. \"Schule\"."),
    },
  },
  async (a) => {
    const body = { summary: a.summary };
    if (a.calendarId !== undefined) body.calendarId = a.calendarId;
    if (a.description !== undefined) body.description = a.description;
    if (a.dueDate) body.due = { kind: "date", key: a.dueDate };
    else if (a.dueMs) body.due = { kind: "time", ms: a.dueMs };
    if (a.category !== undefined) body.category = a.category;
    return api("POST", "/api/tasks", body);
  }
);

makeTool(
  "update_task",
  {
    title: "Task bearbeiten",
    description:
      "Aufgabe ändern: Titel/Beschreibung, abhaken (completed), Fälligkeit (dueDate/dueMs oder removeDue=true entfernen), Kategorie (clearCategory=true entfernen).",
    inputSchema: {
      calendarId: z.string(),
      uid: z.string().describe("iCal-UID des Tasks (aus tasks)."),
      summary: z.string().optional(),
      description: z.string().optional(),
      completed: z.boolean().optional().describe("true = abhaken, false = wieder öffnen."),
      dueDate: z.string().optional().describe("Neues Fälligkeitsdatum ohne Uhrzeit, YYYY-MM-DD."),
      dueMs: z.number().optional().describe("Neue Fälligkeit mit Uhrzeit, Unix epoch ms."),
      removeDue: z.boolean().optional().describe("true = Fälligkeitsdatum entfernen."),
      category: z.string().optional().describe("Neue Kategorie (Namen aus categories)."),
      clearCategory: z.boolean().optional().describe("true = Kategorie entfernen."),
    },
  },
  async (a) => {
    const body = {};
    if (a.summary !== undefined) body.summary = a.summary;
    if (a.description !== undefined) body.description = a.description;
    if (a.completed !== undefined) body.completed = a.completed;
    if (a.removeDue) body.due = { kind: "none" };
    else if (a.dueDate) body.due = { kind: "date", key: a.dueDate };
    else if (a.dueMs) body.due = { kind: "time", ms: a.dueMs };
    if (a.clearCategory) body.category = null;
    else if (a.category !== undefined) body.category = a.category;
    return api(
      "PATCH",
      `/api/tasks/${encodeURIComponent(a.calendarId)}/${encodeURIComponent(a.uid)}`,
      body
    );
  }
);

makeTool(
  "complete_task",
  {
    title: "Task abhaken",
    description: "Aufgabe abhaken (oder mit completed=false wieder öffnen).",
    inputSchema: {
      calendarId: z.string(),
      uid: z.string(),
      completed: z.boolean().default(true).describe("true = abhaken (Default), false = wieder öffnen."),
    },
  },
  async (a) =>
    api(
      "PATCH",
      `/api/tasks/${encodeURIComponent(a.calendarId)}/${encodeURIComponent(a.uid)}`,
      { completed: a.completed }
    )
);

makeTool(
  "delete_task",
  {
    title: "Task löschen",
    description: "Aufgabe endgültig löschen (calendarId + uid aus dem Tool tasks). Benötigt confirm=true — vorher den User fragen.",
    inputSchema: {
      calendarId: z.string(),
      uid: z.string(),
      confirm: z.boolean().optional().describe("true = mit dem User bestätigt."),
    },
  },
  async (a) => {
    requireConfirm(a, "delete_task");
    return api("DELETE", `/api/tasks/${encodeURIComponent(a.calendarId)}/${encodeURIComponent(a.uid)}`);
  }
);

// ── Workflows ──────────────────────────────────────────────────────────────

makeTool(
  "workflows",
  {
    title: "Workflows auflisten",
    description:
      "Alle Workflows (sequenzielle Aufgaben-Checklisten) mit Fortschritt, aktivem und nächstem Schritt auflisten.",
  },
  async () => {
    const data = await api("GET", "/api/workflows");
    return (data ?? []).map(compactWorkflow);
  }
);

makeTool(
  "get_workflow",
  {
    title: "Workflow laden",
    description: "Einen Workflow inkl. aller Schritte (mit Done-Status) laden.",
    inputSchema: { id: z.string() },
  },
  async ({ id }) => compactWorkflowDetail(await api("GET", `/api/workflows/${encodeURIComponent(id)}`))
);

makeTool(
  "create_workflow",
  {
    title: "Workflow anlegen",
    description:
      "Neuen Workflow (sequenzielle Checkliste) anlegen. steps = Schritt-Titel in der gewünschten Reihenfolge.",
    inputSchema: {
      title: z.string(),
      steps: z.array(z.string()).min(1).describe("Schritt-Titel in Reihenfolge."),
    },
  },
  async (a) => compactWorkflowDetail(await api("POST", "/api/workflows", a))
);

makeTool(
  "update_workflow",
  {
    title: "Workflow bearbeiten",
    description: "Workflow-Titel und/oder Notizen ändern.",
    inputSchema: {
      id: z.string(),
      title: z.string().optional(),
      notes: z.string().optional(),
    },
  },
  async (a) => {
    const body = {};
    if (a.title !== undefined) body.title = a.title;
    if (a.notes !== undefined) body.notes = a.notes;
    return compactWorkflowDetail(
      await api("PATCH", `/api/workflows/${encodeURIComponent(a.id)}`, body)
    );
  }
);

makeTool(
  "delete_workflow",
  {
    title: "Workflow löschen",
    description: "Workflow inkl. aller Schritte löschen. Benötigt confirm=true — vorher den User fragen.",
    inputSchema: {
      id: z.string(),
      confirm: z.boolean().optional().describe("true = mit dem User bestätigt."),
    },
  },
  async (a) => {
    requireConfirm(a, "delete_workflow");
    return api("DELETE", `/api/workflows/${encodeURIComponent(a.id)}`);
  }
);

makeTool(
  "add_workflow_step",
  {
    title: "Schritt anfügen",
    description: "Neuen Schritt am Ende eines Workflows anhängen.",
    inputSchema: {
      id: z.string(),
      title: z.string().describe("Titel des neuen Schritts."),
    },
  },
  async (a) =>
    compactWorkflowDetail(
      await api("POST", `/api/workflows/${encodeURIComponent(a.id)}/steps`, { title: a.title })
    )
);

makeTool(
  "update_workflow_step",
  {
    title: "Schritt bearbeiten",
    description:
      "Schritt eines Workflows ändern: Titel und/oder erledigen (done=true — der Workflow springt weiter).",
    inputSchema: {
      id: z.string(),
      stepId: z.string().describe("Schritt-ID (aus get_workflow)."),
      title: z.string().optional(),
      done: z.boolean().optional().describe("true = Schritt als erledigt markieren."),
    },
  },
  async (a) => {
    const body = {};
    if (a.title !== undefined) body.title = a.title;
    if (a.done !== undefined) body.done = a.done;
    return compactWorkflowDetail(
      await api(
        "PATCH",
        `/api/workflows/${encodeURIComponent(a.id)}/steps/${encodeURIComponent(a.stepId)}`,
        body
      )
    );
  }
);

makeTool(
  "delete_workflow_step",
  {
    title: "Schritt löschen",
    description: "Einen Schritt aus einem Workflow entfernen. Benötigt confirm=true — vorher den User fragen.",
    inputSchema: {
      id: z.string(),
      stepId: z.string(),
      confirm: z.boolean().optional().describe("true = mit dem User bestätigt."),
    },
  },
  async (a) => {
    requireConfirm(a, "delete_workflow_step");
    return api(
      "DELETE",
      `/api/workflows/${encodeURIComponent(a.id)}/steps/${encodeURIComponent(a.stepId)}`
    );
  }
);

makeTool(
  "reset_workflow",
  {
    title: "Workflow zurücksetzen",
    description: "Alle Schritte eines Workflows auf offen zurücksetzen.",
    inputSchema: { id: z.string() },
  },
  async ({ id }) =>
    compactWorkflowDetail(await api("POST", `/api/workflows/${encodeURIComponent(id)}/reset`))
);

// ── Start ──────────────────────────────────────────────────────────────────

const transport = new StdioServerTransport();
await server.connect(transport);
console.error(`Horizont MCP-Server bereit (Horizont: ${BASE_URL})`);
