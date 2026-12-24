// Smoke-Test: Mock-Horizont-API + echter MCP-Server (stdio).
// Prüft: initialize, tools/list, tools/call (Lesen + Schreiben + Kalender-
// Verwaltung), month/search-Scopes, recurrence/occurrenceMs, confirm-Gates,
// Fehlerfall (401).

import http from "node:http";
import { spawn } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

// ── Mock-API ───────────────────────────────────────────────────────────────

const requests = [];

const mock = http.createServer((req, res) => {
  const body = [];
  req.on("data", (c) => body.push(c));
  req.on("end", () => {
    const parsed = body.length ? JSON.parse(Buffer.concat(body).toString()) : null;
    requests.push({ method: req.method, url: req.url, token: req.headers.authorization ?? null, body: parsed });
    res.setHeader("Content-Type", "application/json");

    if (req.headers.authorization !== "Bearer hz_test") {
      res.statusCode = 401;
      return res.end(JSON.stringify({ error: "Kein oder ungültiges API-Token." }));
    }

    const u = new URL(req.url, "http://x");
    const p = u.pathname;

    if (req.method === "GET" && p === "/api/auth/me") {
      return res.end(JSON.stringify({ user: { id: "u1", username: "test", createdAt: 0, lastLoginAt: null } }));
    }
    if (req.method === "GET" && p === "/api/calendars") {
      return res.end(JSON.stringify({
        configured: true,
        calendars: [
          { id: "cal-personal", name: "Persönlich", color: "#4f46e5", url: "http://dav/cals/personal", connectionName: "Dav", connectionId: "conn1", role: "primary", writable: true, writeDisabled: false, hidden: false, isDefault: true, order: null, colorOverride: null, supportedComponents: ["VEVENT", "VTODO"] },
          { id: "cal-schule", name: "Schule", color: "#dc2626", url: "http://dav/cals/schule", connectionName: "Dav", connectionId: "conn1", role: "primary", writable: true, writeDisabled: false, hidden: false, isDefault: false, order: null, colorOverride: null, supportedComponents: ["VEVENT", "VTODO"] },
        ],
        errors: [],
        primaryId: "conn1",
      }));
    }
    if (req.method === "GET" && p === "/api/settings") {
      return res.end(JSON.stringify({
        configured: true,
        primaryId: "conn1",
        connections: [
          { id: "conn1", name: "Dav", url: "http://dav", username: "test", hasPassword: true, role: "primary", provider: "other" },
        ],
      }));
    }
    if (req.method === "GET" && p === "/api/events") {
      if (u.searchParams.get("scope") === "month") {
        return res.end(JSON.stringify({
          monthKey: u.searchParams.get("monat") ?? "2026-10", eventCount: 1, canPrev: true, canNext: true,
          rangeStart: "2026-10-01", rangeEnd: "2026-10-31",
          days: [{ dayKey: "2026-10-30", label: "30.10.", isToday: true, events: [event("uid-m", "Monats-Termin", true), overdueTask()] }],
        }));
      }
      if (u.searchParams.get("scope") === "search") {
        return res.end(JSON.stringify({
          events: [
            event("uid-2", "Mathe-Klausur", true),
            overdueTask(),
            { id: "t1", uid: "task-1", kind: "task", calendarId: "cal-schule", calendarName: "Schule", calendarColor: "#dc2626", summary: "Mathe lernen", allDay: true, startMs: 1794219000000, endMs: 1794305400000, completed: false, dueKey: "2026-11-10", category: "Schule" },
          ],
          workflows: [workflow("w1", "Tägliche Routine", [
            { id: "s1", title: "Frühstück", done: true },
            { id: "s2", title: "Einschlagen", done: false },
          ])],
          truncated: false,
        }));
      }
      if (u.searchParams.get("scope") === "archive") {
        return res.end(JSON.stringify({
          monthKey: "2026-09", eventCount: 1, canPrev: false, canNext: true,
          rangeStart: "2026-09-10", rangeEnd: "2026-09-25",
          days: [{ dayKey: "2026-09-15", label: "15.09.", isToday: false, events: [event("uid-old", "Alt-Termin"), overdueTask()] }],
        }));
      }
      return res.end(JSON.stringify({
        todayKey: "2026-10-30", generatedAt: Date.now(), configured: true,
        panels: [
          { id: "past", title: "Vergangenheit", subtitle: "x", eventCount: 0, defaultOpen: false, days: [] },
          { id: "now", title: "Jetzt", subtitle: "x", eventCount: 1, defaultOpen: true, days: [
            { dayKey: "2026-10-30", label: "Heute", isToday: true, events: [event("uid-1", "Standup", true), overdueTask({ overdue: true })] },
          ] },
          { id: "future", title: "Zukunft", subtitle: "x", eventCount: 1, defaultOpen: true, days: [
            { dayKey: "2026-11-10", label: "10.11.", isToday: false, events: [event("uid-2", "Mathe-Klausur", true)] },
          ] },
        ],
      }));
    }
    if (req.method === "GET" && p === "/api/categories") {
      return res.end(JSON.stringify({
        categories: [
          { name: "Schule", color: "#2563eb" },
          { name: "Hoch", color: "#dc2626" },
        ],
      }));
    }
    if (req.method === "GET" && p === "/api/tasks") {
      return res.end(JSON.stringify({
        configured: true,
        tasks: [
          { id: "t1", uid: "task-1", calendarId: "cal-schule", calendarName: "Schule", calendarColor: "#dc2626", summary: "Mathe lernen", completed: false, dueKey: "2026-11-10", category: "Schule" },
          { id: "t2", uid: "task-2", calendarId: "cal-schule", calendarName: "Schule", calendarColor: "#dc2626", summary: "Erledigt", completed: true },
        ],
      }));
    }
    if (req.method === "POST" && p === "/api/events") {
      res.statusCode = 201;
      const item = { ...event("uid-new", parsed.summary), calendarId: parsed.calendarId ?? "cal-personal", startMs: parsed.startMs ?? 0, endMs: parsed.endMs ?? 0, allDay: parsed.allDay };
      if (parsed.recurrence) item.recurring = true;
      return res.end(JSON.stringify(item));
    }
    if (req.method === "POST" && p === "/api/tasks") {
      res.statusCode = 201;
      return res.end(JSON.stringify({ id: "t3", uid: "task-3", calendarId: parsed.calendarId, calendarName: "Schule", summary: parsed.summary, completed: false, dueKey: parsed.due?.key, category: parsed.category }));
    }
    const stepMatch = p.match(/^\/api\/workflows\/([^/]+)\/steps$/);
    if (req.method === "POST" && stepMatch) {
      res.statusCode = 201;
      return res.end(JSON.stringify(workflow("w1", "Tägliche Routine", [
        { id: "s1", title: "Frühstück", done: true },
        { id: "s2", title: parsed.title, done: false },
      ])));
    }
    const wfMatch = p.match(/^\/api\/workflows(?:\/([^/]+))?$/);
    if (wfMatch && req.method === "GET" && p === "/api/workflows") {
      return res.end(JSON.stringify([workflow("w1", "Tägliche Routine", [
        { id: "s1", title: "Frühstück", done: true },
        { id: "s2", title: "Einschlagen", done: false },
      ])]));
    }
    if (wfMatch && req.method === "GET") {
      return res.end(JSON.stringify(workflow("w1", "Tägliche Routine", [
        { id: "s1", title: "Frühstück", done: true },
        { id: "s2", title: "Einschlagen", done: false },
      ])));
    }
    if (wfMatch && req.method === "POST") {
      res.statusCode = 201;
      return res.end(JSON.stringify(workflow("w-new", parsed.title, parsed.steps.map((t, i) => ({ id: `sn${i}`, title: t, done: false })))));
    }
    if (req.method === "DELETE" && wfMatch && wfMatch[1]) {
      return res.end(JSON.stringify({ ok: true }));
    }
    const wfStepDel = p.match(/^\/api\/workflows\/([^/]+)\/steps\/([^/]+)$/);
    if (req.method === "DELETE" && wfStepDel) {
      return res.end(JSON.stringify({ ok: true }));
    }

    // ── Kalender-Verwaltung (CRUD) ────────────────────────────────────────────
    if (req.method === "POST" && p === "/api/calendars") {
      res.statusCode = 201;
      return res.end(JSON.stringify({
        id: "cal-neu", name: parsed.name, color: parsed.color ?? "#059669", url: "http://dav/cals/neu",
        connectionName: "Dav", connectionId: parsed.connectionId, role: "primary",
        writable: true, writeDisabled: false, hidden: false, isDefault: false, order: null,
        colorOverride: parsed.color ?? null, supportedComponents: parsed.components ?? ["VEVENT", "VTODO"],
      }));
    }
    const calMatch = p.match(/^\/api\/calendars\/([^/]+)$/);
    if (calMatch && req.method === "PATCH") {
      return res.end(JSON.stringify({
        id: calMatch[1], name: parsed?.name ?? "Schule", color: parsed?.color ?? "#dc2626",
        url: "http://dav/cals/schule", connectionName: "Dav", connectionId: "conn1", role: "primary",
        writable: true, writeDisabled: Boolean(parsed?.writeDisabled), hidden: Boolean(parsed?.hidden),
        isDefault: parsed?.isDefault ?? false, order: parsed?.order ?? null,
        colorOverride: parsed?.color === null ? null : (parsed?.color ?? null),
        supportedComponents: ["VEVENT", "VTODO"],
      }));
    }
    if (calMatch && req.method === "DELETE") {
      // Server-Verhalten: Löschbestätigung = exakter Name
      if (parsed?.name !== "Schule") {
        res.statusCode = 403;
        return res.end(JSON.stringify({ error: "Name stimmt nicht mit dem Kalendernamen überein." }));
      }
      return res.end(JSON.stringify({ ok: true }));
    }

    // ── Detail-Routen: Events und Tasks ───────────────────────────────────────
    const evMatch = p.match(/^\/api\/events\/([^/]+)\/([^/]+)$/);
    if (evMatch && req.method === "PATCH") {
      const item = { ...event(evMatch[2], parsed?.summary ?? "?", true) };
      if (parsed?.occurrenceMs !== undefined) item.occurrenceMs = parsed.occurrenceMs;
      return res.end(JSON.stringify(item));
    }
    if (evMatch && req.method === "DELETE") {
      return res.end(JSON.stringify({ ok: true }));
    }
    const taskMatch = p.match(/^\/api\/tasks\/([^/]+)\/([^/]+)$/);
    if (taskMatch && req.method === "PATCH") {
      return res.end(JSON.stringify({
        id: "t1", uid: taskMatch[2], calendarId: taskMatch[1], calendarName: "Schule",
        summary: parsed?.summary ?? "Mathe lernen", completed: Boolean(parsed?.completed),
      }));
    }
    if (taskMatch && req.method === "DELETE") {
      return res.end(JSON.stringify({ ok: true }));
    }
    res.statusCode = 404;
    res.end(JSON.stringify({ error: `Mock kennt ${req.method} ${p} nicht` }));
  });
});

function event(uid, summary, timed = false) {
  const start = new Date("2026-10-30T09:00:00").getTime();
  return {
    id: "e" + uid, uid, calendarId: "cal-personal", calendarName: "Persönlich", calendarColor: "#4f46e5",
    summary, allDay: !timed, startMs: start, endMs: start + 3600000,
  };
}
/** Überfällige Aufgabe als Timeline-Eintrag; overdue setzt das Backend nur in scope=main. */
function overdueTask(extra = {}) {
  const due = new Date("2026-10-20T00:00:00").getTime();
  return {
    id: "task:cal-schule:task-alt", uid: "task-alt", kind: "task", calendarId: "cal-schule", calendarName: "Schule",
    calendarColor: "#dc2626", summary: "Referat abgeben", allDay: true, startMs: due, endMs: due + 1,
    completed: false, completedAt: null, dueKey: "2026-10-20", category: "Schule", ...extra,
  };
}
function workflow(id, title, steps) {
  const done = steps.filter((s) => s.done).length;
  return {
    id, title, notes: "", createdAt: 0, updatedAt: 0, completedAt: null,
    activeStepId: steps.find((s) => !s.done)?.id ?? null,
    steps: steps.map((s) => ({ ...s, completedAt: s.done ? 1 : null })),
    progress: steps.length ? done / steps.length : 0,
  };
}

// ── MCP-Client (stdio, JSON-RPC) ───────────────────────────────────────────

function startMcpServer(env) {
  const child = spawn(process.execPath, [path.join(__dirname, "..", "index.mjs")], {
    env: { ...process.env, ...env },
    stdio: ["pipe", "pipe", "pipe"],
  });
  let buf = "";
  const pending = new Map();
  const childErr = [];
  child.stderr.on("data", (d) => childErr.push(d.toString()));
  child.stdout.on("data", (d) => {
    buf += d.toString();
    let i;
    while ((i = buf.indexOf("\n")) >= 0) {
      const line = buf.slice(0, i).trim();
      buf = buf.slice(i + 1);
      if (!line) continue;
      const msg = JSON.parse(line);
      if (msg.id !== undefined && pending.has(msg.id)) {
        pending.get(msg.id)(msg);
        pending.delete(msg.id);
      }
    }
  });
  let nextId = 1;
  return {
    child,
    childErr,
    request(method, params) {
      const id = nextId++;
      const line = JSON.stringify({ jsonrpc: "2.0", id, method, params });
      child.stdin.write(line + "\n");
      return new Promise((resolve, reject) => {
        pending.set(id, resolve);
        setTimeout(() => {
          if (pending.has(id)) {
            pending.delete(id);
            reject(new Error(`Timeout auf ${method}. stderr: ${childErr.join("")}`));
          }
        }, 10000);
      });
    },
    notify(method, params) {
      child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method, params }) + "\n");
    },
  };
}

// ── Testlauf ───────────────────────────────────────────────────────────────

let failures = 0;
function check(name, cond, extra = "") {
  if (cond) console.log(`  ok  ${name}`);
  else {
    failures++;
    console.log(`FAIL  ${name} ${extra}`);
  }
}
function toolText(result) {
  if (result.isError) return null;
  return JSON.parse(result.content[0].text);
}

// Freier Port vom Betriebssystem: parallele Läufe kollidieren sonst auf einem festen Port.
await new Promise((r) => mock.listen(0, "127.0.0.1", r));
const MOCK_URL = `http://127.0.0.1:${mock.address().port}`;

const env = { HORIZONT_URL: MOCK_URL, HORIZONT_TOKEN: "hz_test" };
const mcp = startMcpServer(env);

try {
  const init = await mcp.request("initialize", {
    protocolVersion: "2025-06-18",
    capabilities: {},
    clientInfo: { name: "smoke", version: "0.0.1" },
  });
  check("initialize", init.result?.serverInfo?.name === "horizont", JSON.stringify(init));
  mcp.notify("notifications/initialized");

  const tools = await mcp.request("tools/list", {});
  const names = tools.result.tools.map((t) => t.name).sort();
  console.log(`  tools (${names.length}): ${names.join(", ")}`);
  for (const expected of [
    "calendars", "check_connection", "connections", "events", "create_event", "update_event", "delete_event",
    "create_calendar", "update_calendar", "delete_calendar",
    "categories", "tasks", "create_task", "update_task", "complete_task", "delete_task",
    "workflows", "get_workflow", "create_workflow", "update_workflow", "delete_workflow",
    "add_workflow_step", "update_workflow_step", "delete_workflow_step", "reset_workflow",
  ]) {
    check(`tool ${expected}`, names.includes(expected));
  }

  const me = toolText((await mcp.request("tools/call", { name: "check_connection", arguments: {} })).result);
  check("check_connection", me?.user === "test" && me?.configured === true, JSON.stringify(me));

  const cals = toolText((await mcp.request("tools/call", { name: "calendars", arguments: {} })).result);
  check("calendars", cals?.calendars?.length === 2 && cals.calendars[0].calendarId === "cal-personal");
  check(
    "calendars Anreicherung (isDefault/writable/connectionId)",
    cals?.calendars?.[0]?.isDefault === true &&
      cals.calendars[0].writable === true &&
      cals.calendars[0].connectionId === "conn1",
    JSON.stringify(cals?.calendars?.[0])
  );

  const conns = toolText((await mcp.request("tools/call", { name: "connections", arguments: {} })).result);
  check(
    "connections",
    conns?.configured === true && conns?.primaryId === "conn1" && conns?.connections?.[0]?.connectionId === "conn1",
    JSON.stringify(conns)
  );

  const ev = toolText((await mcp.request("tools/call", { name: "events", arguments: { scope: "main" } })).result);
  const evs = ev?.days?.flatMap((d) => d.events) ?? [];
  check("events main", ev?.todayKey === "2026-10-30" && evs.length === 3 && evs.some((e) => e.summary === "Mathe-Klausur"), JSON.stringify(ev));

  // Regression: Aufgaben dürfen in keiner events-Ansicht wie Termine aussehen.
  const isTask = (e, overdue) =>
    e?.kind === "task" && e.completed === false && e.due === "2026-10-20" && e.category === "Schule" &&
    e.overdue === overdue;
  const mainTask = evs.find((e) => e.uid === "task-alt");
  check("events main: überfällige Aufgabe erkennbar", isTask(mainTask, true), JSON.stringify(mainTask));
  check(
    "events main: Termine ohne Aufgabenfelder",
    evs.filter((e) => e.uid !== "task-alt").every((e) =>
      ["kind", "completed", "due", "overdue", "category"].every((k) => !(k in e)) && e.start && e.end),
    JSON.stringify(evs)
  );

  const arch = toolText((await mcp.request("tools/call", { name: "events", arguments: { scope: "archive", monat: "2026-09" } })).result);
  check("events archive", arch?.monthKey === "2026-09" && arch?.days?.length === 1);

  const mon = toolText((await mcp.request("tools/call", { name: "events", arguments: { scope: "month", monat: "2026-10" } })).result);
  check(
    "events month",
    mon?.monthKey === "2026-10" && mon?.canNext === true && mon?.days?.[0]?.events?.[0]?.summary === "Monats-Termin",
    JSON.stringify(mon)
  );
  const monReq = requests.find((r) => r.method === "GET" && r.url.includes("scope=month"));
  check("events month → monat-Parameter", monReq?.url?.includes("monat=2026-10"), monReq?.url);

  const srch = toolText((await mcp.request("tools/call", { name: "events", arguments: { scope: "search", q: "Mathe" } })).result);
  check(
    "events search (Termine + Tasks + Workflows)",
    srch?.events?.length === 3 &&
      srch.events.some((e) => e.kind === "task" && e.completed === false && e.category === "Schule") &&
      srch.workflows?.[0]?.title === "Tägliche Routine",
    JSON.stringify(srch)
  );
  for (const [scope, list] of [
    ["archive", arch?.days?.[0]?.events],
    ["month", mon?.days?.[0]?.events],
    ["search", srch?.events],
  ]) {
    const task = list?.find((e) => e.uid === "task-alt");
    check(`events ${scope}: Aufgabenfelder`, isTask(task, undefined), JSON.stringify(task));
  }
  const srchReq = requests.find((r) => r.method === "GET" && r.url.includes("scope=search"));
  check("events search → q-Parameter", srchReq?.url?.includes("q=Mathe"), srchReq?.url);
  const srchShort = toolText((await mcp.request("tools/call", { name: "events", arguments: { scope: "search", q: "M" } })).result);
  check(
    "events search zu kurz → Hinweis ohne API-Call",
    srchShort?.hint && Array.isArray(srchShort?.events) && srchShort.events.length === 0 &&
      requests.filter((r) => r.method === "GET" && r.url.includes("scope=search")).length === 1
  );

  const created = toolText((await mcp.request("tools/call", {
    name: "create_event",
    arguments: { calendarId: "cal-personal", summary: "Klausur", allDay: false, startMs: 1794219000000, endMs: 1794226200000 },
  })).result);
  check("create_event", created?.uid === "uid-new" && created?.summary === "Klausur");
  const evReq = requests.find((r) => r.url === "/api/events" && r.method === "POST");
  check("create_event body", evReq?.body?.calendarId === "cal-personal" && evReq?.body?.startMs === 1794219000000);

  const created2 = toolText((await mcp.request("tools/call", {
    name: "create_event",
    arguments: { summary: "Wöchentliches Stehen", allDay: true, dayKey: "2026-11-02", recurrence: "weekly" },
  })).result);
  check(
    "create_event ohne calendarId → Defaultkalender + recurring",
    created2?.uid === "uid-new" && created2?.recurring === true && created2?.calendarId === "cal-personal",
    JSON.stringify(created2)
  );
  const evReqs = requests.filter((r) => r.url === "/api/events" && r.method === "POST");
  check(
    "create_event body ohne calendarId, mit recurrence",
    evReqs.length === 2 && evReqs[1].body.recurrence === "weekly" && !("calendarId" in evReqs[1].body),
    JSON.stringify(evReqs[1]?.body)
  );

  const upd = toolText((await mcp.request("tools/call", {
    name: "update_event",
    arguments: {
      calendarId: "cal-personal", uid: "uid-1", summary: "Standup (verschoben)", allDay: false,
      startMs: 1794222600000, endMs: 1794226200000, occurrenceMs: 1794219000000,
    },
  })).result);
  const updReq = requests.find((r) => r.method === "PATCH" && r.url.startsWith("/api/events/cal-personal/uid-1"));
  check(
    "update_event mit occurrenceMs",
    upd?.occurrenceMs === 1794219000000 && updReq?.body?.occurrenceMs === 1794219000000,
    JSON.stringify({ upd, body: updReq?.body })
  );

  const delNo = await mcp.request("tools/call", { name: "delete_event", arguments: { calendarId: "cal-personal", uid: "uid-1" } });
  check(
    "delete_event ohne confirm → isError",
    delNo.result?.isError === true && /confirm/.test(delNo.result.content[0].text),
    JSON.stringify(delNo.result)
  );
  const delYes = toolText((await mcp.request("tools/call", { name: "delete_event", arguments: { calendarId: "cal-personal", uid: "uid-1", confirm: true } })).result);
  check("delete_event mit confirm", delYes?.ok === true);
  check(
    "delete_event → DELETE-Request",
    requests.some((r) => r.method === "DELETE" && r.url.startsWith("/api/events/cal-personal/uid-1"))
  );

  const ts = toolText((await mcp.request("tools/call", { name: "tasks", arguments: {} })).result);
  check("tasks (nur offen)", ts?.count === 1 && ts?.tasks?.[0]?.summary === "Mathe lernen");

  const ct = toolText((await mcp.request("tools/call", {
    name: "create_task",
    arguments: { calendarId: "cal-schule", summary: "Übung", dueDate: "2026-11-10", category: "Schule" },
  })).result);
  check("create_task", ct?.uid === "task-3" && ct?.dueKey === "2026-11-10");
  const taskReq = requests.find((r) => r.url === "/api/tasks" && r.method === "POST");
  check("create_task due-Mapping", taskReq?.body?.due?.kind === "date" && taskReq.body.due.key === "2026-11-10" && taskReq.body.category === "Schule", JSON.stringify(taskReq?.body));

  const ct2 = toolText((await mcp.request("tools/call", {
    name: "create_task",
    arguments: { summary: "Ohne Kalender", dueDate: "2026-11-11" },
  })).result);
  const taskReqs = requests.filter((r) => r.url === "/api/tasks" && r.method === "POST");
  check(
    "create_task ohne calendarId → kein calendarId im Body",
    ct2?.uid === "task-3" && taskReqs.length === 2 && !("calendarId" in taskReqs[1].body),
    JSON.stringify(taskReqs[1]?.body)
  );

  const dtNo = await mcp.request("tools/call", { name: "delete_task", arguments: { calendarId: "cal-schule", uid: "task-1" } });
  check(
    "delete_task ohne confirm → isError",
    dtNo.result?.isError === true && /confirm/.test(dtNo.result.content[0].text),
    JSON.stringify(dtNo.result)
  );
  const dtYes = toolText((await mcp.request("tools/call", { name: "delete_task", arguments: { calendarId: "cal-schule", uid: "task-1", confirm: true } })).result);
  check("delete_task mit confirm", dtYes?.ok === true);

  const catRes = toolText((await mcp.request("tools/call", { name: "categories", arguments: {} })).result);
  check("categories", Array.isArray(catRes?.categories) && catRes.categories.some((c) => c.name === "Schule"), JSON.stringify(catRes));

  const wfs = toolText((await mcp.request("tools/call", { name: "workflows", arguments: {} })).result);
  check("workflows", Array.isArray(wfs) && wfs[0].progress === 0.5 && wfs[0].nextStep?.title === "Einschlagen", JSON.stringify(wfs));

  const step = toolText((await mcp.request("tools/call", {
    name: "add_workflow_step",
    arguments: { id: "w1", title: "Abendessen" },
  })).result);
  check("add_workflow_step", step?.steps?.some((s) => s.title === "Abendessen"));

  const wdNo = await mcp.request("tools/call", { name: "delete_workflow", arguments: { id: "w1" } });
  check(
    "delete_workflow ohne confirm → isError",
    wdNo.result?.isError === true && /confirm/.test(wdNo.result.content[0].text),
    JSON.stringify(wdNo.result)
  );
  const wdYes = toolText((await mcp.request("tools/call", { name: "delete_workflow", arguments: { id: "w1", confirm: true } })).result);
  check("delete_workflow mit confirm", wdYes?.ok === true);

  const wsdNo = await mcp.request("tools/call", { name: "delete_workflow_step", arguments: { id: "w1", stepId: "s1" } });
  check(
    "delete_workflow_step ohne confirm → isError",
    wsdNo.result?.isError === true && /confirm/.test(wsdNo.result.content[0].text),
    JSON.stringify(wsdNo.result)
  );
  const wsdYes = toolText((await mcp.request("tools/call", { name: "delete_workflow_step", arguments: { id: "w1", stepId: "s1", confirm: true } })).result);
  check("delete_workflow_step mit confirm", wsdYes?.ok === true);

  // ── Kalender-Verwaltung ────────────────────────────────────────────────────

  const calNew = toolText((await mcp.request("tools/call", {
    name: "create_calendar",
    arguments: { connectionId: "conn1", name: "Projekte", color: "#059669" },
  })).result);
  check(
    "create_calendar",
    calNew?.calendarId === "cal-neu" && calNew?.name === "Projekte" && calNew?.connectionId === "conn1",
    JSON.stringify(calNew)
  );

  const calUpd = toolText((await mcp.request("tools/call", {
    name: "update_calendar",
    arguments: { calendarId: "cal-schule", isDefault: true },
  })).result);
  const calUpdReq = requests.find((r) => r.method === "PATCH" && r.url === "/api/calendars/cal-schule");
  check(
    "update_calendar (isDefault)",
    calUpd?.isDefault === true && calUpdReq?.body?.isDefault === true,
    JSON.stringify({ calUpd, body: calUpdReq?.body })
  );

  const calDelNo = await mcp.request("tools/call", {
    name: "delete_calendar",
    arguments: { calendarId: "cal-schule", name: "Schule" },
  });
  check(
    "delete_calendar ohne confirm → isError",
    calDelNo.result?.isError === true && /confirm/.test(calDelNo.result.content[0].text),
    JSON.stringify(calDelNo.result)
  );
  const calDelName = await mcp.request("tools/call", {
    name: "delete_calendar",
    arguments: { calendarId: "cal-schule", name: "Falsch", confirm: true },
  });
  check(
    "delete_calendar mit falschem Namen → Fehler",
    calDelName.result?.isError === true && /Name/.test(calDelName.result.content[0].text),
    JSON.stringify(calDelName.result)
  );
  const calDel = toolText((await mcp.request("tools/call", {
    name: "delete_calendar",
    arguments: { calendarId: "cal-schule", name: "Schule", confirm: true },
  })).result);
  check("delete_calendar mit confirm + exaktem Namen", calDel?.ok === true);

  // Fehlerfall: falscher Token → isError mit Nachricht, kein Crash
  const bad = startMcpServer({ HORIZONT_URL: MOCK_URL, HORIZONT_TOKEN: "hz_falsch" });
  await bad.request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "smoke2", version: "0" } });
  bad.notify("notifications/initialized");
  const err = await bad.request("tools/call", { name: "tasks", arguments: {} });
  check("401 → isError", err.result?.isError === true && /Token/.test(err.result.content[0].text), JSON.stringify(err.result));
  bad.child.kill();

  // Fehlerfall: Token-Datei-Reader
  const noTok = startMcpServer({ HORIZONT_URL: MOCK_URL, HORIZONT_TOKEN_FILE: "/tmp/opencode/horizont-test-token" });
  await noTok.request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "smoke3", version: "0" } });
  noTok.notify("notifications/initialized");
  const err2 = await noTok.request("tools/call", { name: "tasks", arguments: {} });
  check("fehlender Token → Hinweis", err2.result?.isError === true && /API-Token/.test(err2.result.content[0].text));
  noTok.child.kill();
} finally {
  mcp.child.kill();
  mock.close();
}

console.log(failures === 0 ? "\nAlle Tests bestanden." : `\n${failures} Test(s) fehlgeschlagen.`);
process.exit(failures === 0 ? 0 : 1);
