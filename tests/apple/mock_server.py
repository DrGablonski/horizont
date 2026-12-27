#!/usr/bin/env python3
"""Hermetischer Mock des Horizont-Servers für die E2E-Tests der Apple-Apps.

Spricht dieselbe JSON-API wie der echte SvelteKit-Server (`src/routes/api`),
hält aber alles im Speicher: kein CalDAV, keine echten Zugangsdaten, kein
Forgejo. Die Fixture-Daten liegen relativ zu „heute“ (lokale Zeit des
Rechners), damit Vergangenheit/Jetzt/Zukunft immer gefüllt sind — Simulator
und Mock laufen auf demselben Mac und teilen sich die Zeitzone.

Nur Python-Standardbibliothek. Start:

    python3 tests/apple/mock_server.py --port 8765

Test-Steuerung (nicht Teil der echten API):

    POST /__reset     Fixture-Zustand wiederherstellen
    GET  /__requests  Protokoll aller schreibenden API-Aufrufe (JSON-Liste)

Anmeldung: Benutzer `demo`, Passwort `demo`. `GET /api/auth/me` antwortet
immer mit dem Demo-Benutzer (gültige Session), damit die Apps mit
`-serverURL <url>` direkt in der Hauptansicht starten.
"""

from __future__ import annotations

import argparse
import copy
import json
import sys
import threading
import time
import unicodedata
import uuid
from datetime import date, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlsplit

# Zeitfenster wie src/server/lib/constants.ts
NOW_EXTRA_DAYS = 2
FUTURE_DAYS = 30
PAST_DAYS = 14
ARCHIVE_GAP_DAYS = 15
ARCHIVE_TOTAL_DAYS = 365
SEARCH_DAYS = 365
SEARCH_LIMIT = 200

WEEKDAYS_SHORT = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]  # date.weekday()
MONTHS_SHORT = ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]
MONTHS_FULL = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
               "September", "Oktober", "November", "Dezember"]

DEMO_USER = {"id": "user-demo", "username": "demo", "createdAt": 1_700_000_000_000, "lastLoginAt": None}
DEMO_PASSWORD = "demo"
SESSION_COOKIE = "horizont_session=e2e-mock; Path=/; HttpOnly; SameSite=Lax"


# ── Datum ─────────────────────────────────────────────────────────────────

def today() -> date:
    return date.today()


def day_key(d: date) -> str:
    return d.isoformat()


def key_to_date(key: str) -> date:
    return date.fromisoformat(key)


def ms_of(d: date, hour: int = 0, minute: int = 0) -> int:
    return int(datetime(d.year, d.month, d.day, hour, minute).timestamp() * 1000)


def date_of_ms(ms: int) -> date:
    return datetime.fromtimestamp(ms / 1000).date()


def day_label(d: date) -> str:
    t = today()
    if d == t:
        return "Heute"
    if d == t - timedelta(days=1):
        return "Gestern"
    if d == t + timedelta(days=1):
        return "Morgen"
    year = "" if d.year == t.year else f" {d.year}"
    return f"{WEEKDAYS_SHORT[d.weekday()]}, {d.day}. {MONTHS_SHORT[d.month - 1]}{year}"


def now_ms() -> int:
    return int(time.time() * 1000)


# ── Fixture-Zustand ───────────────────────────────────────────────────────

def calendar(cid: str, name: str, color: str, default: bool, order: int) -> dict:
    return {
        "id": cid, "name": name, "color": color,
        "url": f"https://caldav.invalid/{cid}/",
        "connectionName": "Mock-CalDAV", "connectionId": "conn-mock",
        "role": "primary", "writable": True, "writeDisabled": False,
        "hidden": False, "isDefault": default, "order": order,
        "colorOverride": None, "supportedComponents": ["VEVENT", "VTODO"],
    }


def connection(cid: str, name: str, url: str, username: str, role: str, provider: str) -> dict:
    return {"id": cid, "name": name, "url": url, "username": username,
            "hasPassword": True, "role": role, "provider": provider}


def initial_state() -> dict:
    t = today()
    cals = [
        calendar("cal-privat", "Privat", "#2563eb", True, 0),
        calendar("cal-arbeit", "Arbeit", "#16a34a", False, 1),
    ]

    def event(uid, cal, summary, d, hour=None, minutes=60, days=1, location=None):
        if hour is None:
            start, end, all_day = ms_of(d), ms_of(d + timedelta(days=days)), True
        else:
            start = ms_of(d, hour)
            end, all_day = start + minutes * 60_000, False
        return {"kind": "event", "uid": uid, "calendarId": cal, "summary": summary,
                "startMs": start, "endMs": end, "allDay": all_day,
                "location": location, "description": None}

    def task(uid, cal, summary, due=None, category=None, completed=False):
        return {"kind": "task", "uid": uid, "calendarId": cal, "summary": summary,
                "dueKey": day_key(due) if due else None, "category": category,
                "completed": completed, "completedAt": None, "description": None}

    items = [
        event("ev-zahnarzt", "cal-privat", "Zahnarzt", t, hour=10, location="Praxis am Markt"),
        event("ev-meeting", "cal-arbeit", "Team-Meeting", t + timedelta(days=1), hour=9, minutes=30),
        event("ev-oma", "cal-privat", "Geburtstag Oma", t + timedelta(days=6)),
        event("ev-kino", "cal-privat", "Kino mit Lea", t - timedelta(days=2), hour=20, minutes=120),
        # Liegt genau am Archiv-Rand (neuester Archiv-Tag, wie archiveWindow) →
        # immer im neuesten Archiv-Monat.
        event("ev-alt", "cal-arbeit", "Altes Projekttreffen",
              t - timedelta(days=ARCHIVE_GAP_DAYS - 1), hour=14),
        task("task-steuer", "cal-privat", "Steuererklärung abgeben", due=t, category="Hoch"),
        task("task-milch", "cal-privat", "Milch kaufen"),
    ]

    created = now_ms() - 86_400_000
    workflows = [{
        "id": "wf-umzug", "title": "Umzug vorbereiten", "notes": "Fixture-Workflow",
        "createdAt": created, "updatedAt": created, "completedAt": None,
        "activeStepId": "step-1",
        "steps": [
            {"id": "step-1", "title": "Kartons besorgen", "done": False, "completedAt": None},
            {"id": "step-2", "title": "Nachsendeauftrag stellen", "done": False, "completedAt": None},
        ],
        "progress": 0.0,
    }]

    return {
        "calendars": cals,
        "items": items,
        "workflows": workflows,
        "categories": [
            {"name": "Hoch", "color": "#dc2626"},
            {"name": "Schule", "color": "#2563eb"},
            {"name": "Niedrig", "color": "#16a34a"},
        ],
        "notify": {
            "frequency": "manual", "time": "07:00", "weekday": 0, "intervalHours": 24,
            "url": None, "hasToken": False, "prompt": "", "categories": [], "lastRun": None,
        },
        "connections": [connection("conn-mock", "Mock-CalDAV", "https://caldav.invalid/",
                                   "demo", "primary", "generic")],
        "feedback": [],
        "requests": [],
    }


STATE_LOCK = threading.Lock()
STATE: dict = initial_state()


def reset_state() -> None:
    global STATE
    STATE = initial_state()


# ── Ansichten (wie src/server/lib/panels.ts, vereinfacht) ─────────────────

def cal_by_id(cid: str) -> dict | None:
    return next((c for c in STATE["calendars"] if c["id"] == cid), None)


def category_color(name: str | None) -> str | None:
    if not name:
        return None
    for c in STATE["categories"]:
        if c["name"].lower() == name.lower():
            return c["color"]
    return "#64748b"


def task_due_start_ms(item: dict) -> int | None:
    """Fälligkeit einer Aufgabe als Epoch ms (dueMs vor dueKey)."""
    if item.get("dueMs") is not None:
        return int(item["dueMs"])
    if item.get("dueKey"):
        return ms_of(key_to_date(item["dueKey"]))
    return None


def item_view(item: dict, *, anchor_completion: bool = False,
              overdue_override: bool | None = None) -> dict:
    cal = cal_by_id(item["calendarId"]) or {"name": "?", "color": "#64748b"}
    color = cal.get("colorOverride") or cal["color"]
    base = {
        "id": f"{item['kind']}:{item['calendarId']}:{item['uid']}",
        "uid": item["uid"], "calendarId": item["calendarId"],
        "calendarName": cal["name"], "calendarColor": color,
        "summary": item["summary"], "description": item.get("description"),
        "kind": item["kind"],
    }
    if item["kind"] == "task":
        due_key = item.get("dueKey")
        due_ms = item.get("dueMs")
        completed = bool(item.get("completed"))
        completed_at = item.get("completedAt")
        # Erledigte Aufgaben stehen in Monats-/Archivansichten am Tag des
        # Abhakens; offene an ihrer Fälligkeit, undatierte gar nicht.
        if anchor_completion and completed and completed_at is not None:
            due_key = day_key(date_of_ms(completed_at))
            due_ms = None
        anchor_ms = task_due_start_ms({"dueKey": due_key, "dueMs": due_ms})
        start = anchor_ms if anchor_ms is not None else 0
        overdue = bool(
            not completed
            and anchor_ms is not None
            and anchor_ms < ms_of(today())
        )
        if overdue_override is not None:
            overdue = overdue_override
        base.update({
            "startMs": start, "endMs": start + 1, "allDay": True,
            "completed": completed, "completedAt": completed_at,
            "dueKey": due_key, "dueMs": due_ms,
            "category": item.get("category"),
            "categoryColor": category_color(item.get("category")),
            "overdue": overdue,
        })
    else:
        base.update({
            "startMs": item["startMs"], "endMs": item["endMs"], "allDay": item["allDay"],
            "location": item.get("location"),
        })
        if item.get("recurrence"):
            base["recurring"] = True
    return base


def visible_items() -> list[dict]:
    hidden = {c["id"] for c in STATE["calendars"] if c["hidden"]}
    return [i for i in STATE["items"] if i["calendarId"] not in hidden]


def task_matches_day(task: dict, day_start: int, day_end: int,
                     anchor_completion: bool) -> bool:
    if anchor_completion and task.get("completed") and task.get("completedAt") is not None:
        return day_start == ms_of(date_of_ms(task["completedAt"]))
    due_ms = task.get("dueMs")
    if due_ms is not None:
        return day_start <= int(due_ms) < day_end
    if task.get("dueKey"):
        return ms_of(key_to_date(task["dueKey"])) == day_start
    return False


def task_sort_key(task: dict) -> tuple:
    due_ms = task.get("dueMs")
    return (
        1 if task.get("completed") else 0,
        due_ms if due_ms is not None else float("inf"),
        str(task.get("summary", "")).casefold(),
    )


def event_sort_key(event: dict) -> tuple:
    return (event["startMs"], str(event.get("summary", "")).casefold())


def bucket_days_between(first: date, last_excl: date, events: list[dict],
                        tasks: list[dict], *, anchor_completion: bool) -> list[dict]:
    """Gruppiert Termine und Aufgaben pro Tag.

    Termine erscheinen an jedem Tag, den [startMs, endMs) berührt; Aufgaben
    stehen an ihrer Fälligkeit (Monatsansicht: erledigt am Abhak-Tag).
    """
    t = today()
    groups = []
    d = first
    while d < last_excl:
        day_start, day_end = ms_of(d), ms_of(d + timedelta(days=1))
        evs = [
            e for e in events
            if e["startMs"] < day_end and e["endMs"] > day_start
        ]
        evs.sort(key=event_sort_key)
        tks = [
            i for i in tasks
            if task_matches_day(i, day_start, day_end, anchor_completion)
        ]
        tks.sort(key=task_sort_key)
        if evs or tks:
            groups.append({
                "dayKey": day_key(d), "label": day_label(d), "isToday": d == t,
                "events": [item_view(e) for e in evs]
                + [item_view(i, anchor_completion=anchor_completion) for i in tks],
            })
        d += timedelta(days=1)
    return groups


def day_groups(first: date, last_excl: date, *, anchor_completion: bool = True) -> list[dict]:
    vis = visible_items()
    events = [i for i in vis if i["kind"] == "event"]
    tasks = [i for i in vis if i["kind"] == "task"]
    return bucket_days_between(first, last_excl, events, tasks,
                               anchor_completion=anchor_completion)


def main_response() -> dict:
    t = today()
    today_start = ms_of(t)
    ranges = {
        "past": (t - timedelta(days=PAST_DAYS), t),
        "now": (t, t + timedelta(days=NOW_EXTRA_DAYS + 1)),
        "future": (t + timedelta(days=NOW_EXTRA_DAYS + 1),
                   t + timedelta(days=NOW_EXTRA_DAYS + 1 + FUTURE_DAYS)),
    }
    titles = {
        "past": ("Vergangenheit", f"Die letzten {PAST_DAYS} Tage"),
        "now": ("Jetzt", "Heute und die kommenden Tage"),
        "future": ("Zukunft", f"Die nächsten {FUTURE_DAYS} Tage"),
    }
    vis = visible_items()
    events = [i for i in vis if i["kind"] == "event"]
    # Erledigte Aufgaben bleiben draußen; sie stehen nur in den
    # Monats-/Archivansichten.
    open_tasks = [i for i in vis if i["kind"] == "task" and not i.get("completed")]

    # Überfällige offene Aufgaben wandern nach „Heute“ (mit overdue=true),
    # undatierte ebenso ans Ende des heutigen Tages.
    overdue = [
        i for i in open_tasks
        if task_due_start_ms(i) is not None and task_due_start_ms(i) < today_start
    ]
    overdue.sort(key=lambda i: task_due_start_ms(i))
    overdue_ids = {id(i) for i in overdue}
    day_tasks = [i for i in open_tasks if id(i) not in overdue_ids]
    unscheduled = [
        i for i in open_tasks
        if i.get("dueKey") is None and i.get("dueMs") is None
    ]
    unscheduled.sort(key=lambda i: 1 if i.get("completed") else 0)

    panels = []
    for pid in ("past", "now", "future"):
        days = bucket_days_between(
            ranges[pid][0], ranges[pid][1], events, day_tasks,
            anchor_completion=False,
        )
        if pid == "past":
            days.reverse()
        if pid == "now":
            today_group = next((g for g in days if g["dayKey"] == day_key(t)), None)
            if today_group is None:
                today_group = {
                    "dayKey": day_key(t), "label": day_label(t),
                    "isToday": True, "events": [],
                }
                days.insert(0, today_group)
            today_group["events"] = (
                today_group["events"]
                + [item_view(i, overdue_override=True) for i in overdue]
                + [item_view(i) for i in unscheduled]
            )
        panels.append({
            "id": pid, "title": titles[pid][0], "subtitle": titles[pid][1],
            "days": days, "eventCount": sum(len(g["events"]) for g in days),
            "defaultOpen": pid == "now",
        })
    return {"todayKey": day_key(t), "panels": panels, "configured": True, "error": None}


def month_key(d: date) -> str:
    return f"{d.year:04d}-{d.month:02d}"


def is_valid_month_key(key: str | None) -> bool:
    if not isinstance(key, str) or len(key) != 7 or key[4] != "-":
        return False
    if not (key[:4].isdigit() and key[5:].isdigit()):
        return False
    month = int(key[5:])
    return 1 <= month <= 12


def shift_month(key: str, delta: int) -> str:
    y, m = map(int, key.split("-"))
    idx = y * 12 + (m - 1) + delta
    return f"{idx // 12:04d}-{idx % 12 + 1:02d}"


def archive_response(monat: str | None) -> dict:
    t = today()
    # wie archiveWindow in panels.ts: neuester Archiv-Tag ist heute−14
    range_end = t - timedelta(days=ARCHIVE_GAP_DAYS - 1)
    range_start = t - timedelta(days=ARCHIVE_TOTAL_DAYS)
    newest, oldest = day_key(range_end), day_key(range_start)
    latest_month = month_key(range_end)
    key = latest_month
    if is_valid_month_key(monat):
        key = monat
        if key + "-01" > newest:
            key = latest_month
        elif shift_month(key, 1) + "-01" <= oldest:
            key = month_key(range_start)
    y, m = map(int, key.split("-"))
    first = date(y, m, 1)
    nxt = date(y + (m == 12), m % 12 + 1, 1)
    lo, hi = max(first, range_start), min(nxt, range_end + timedelta(days=1))
    days = day_groups(lo, hi, anchor_completion=True) if lo < hi else []
    return {
        "monthKey": key, "days": days, "eventCount": sum(len(g["events"]) for g in days),
        "rangeStart": oldest, "rangeEnd": newest,
        "canPrev": key + "-01" > oldest,
        "canNext": shift_month(key, 1) + "-01" <= newest,
        "configured": True, "error": None,
    }


def calendar_month_response(monat: str | None) -> dict:
    """GET /api/events?scope=month – frei navigierbar, Format wie archive."""
    t = today()
    key = monat if is_valid_month_key(monat) else month_key(t)
    y, m = map(int, key.split("-"))
    first = date(y, m, 1)
    grid_start = first - timedelta(days=first.weekday())  # Montag
    nxt = date(y + (m == 12), m % 12 + 1, 1)
    last = nxt - timedelta(days=1)
    grid_end = last + timedelta(days=6 - last.weekday())
    days = day_groups(grid_start, grid_end + timedelta(days=1), anchor_completion=True)
    return {
        "monthKey": key, "days": days,
        "eventCount": sum(len(g["events"]) for g in days if g["dayKey"].startswith(key)),
        "rangeStart": day_key(grid_start), "rangeEnd": day_key(grid_end),
        "canPrev": True, "canNext": True, "configured": True, "error": None,
    }


def search_normalize(text: str) -> str:
    decomposed = unicodedata.normalize("NFD", str(text))
    return "".join(ch for ch in decomposed if not unicodedata.combining(ch)).lower()


def search_terms(query: str) -> list[str]:
    return [w for w in search_normalize(query).split() if w]


def search_response(q: str) -> dict:
    """GET /api/events?scope=search&q=… – Termine, Aufgaben, Workflows."""
    query = (q or "").strip()
    if len(query) < 2:
        return {"events": [], "workflows": []}
    if len(query) > 200:
        raise ApiError(400, "Suchbegriff ist zu lang.")
    terms = search_terms(query)
    if not terms:
        return {"events": [], "workflows": []}

    def hit(*texts) -> bool:
        hay = search_normalize(" \n ".join(str(x) for x in texts if x))
        return all(term in hay for term in terms)

    def cal_name(item: dict) -> str:
        cal = cal_by_id(item["calendarId"])
        return cal["name"] if cal else ""

    visible = visible_items()
    workflows = [
        w for w in STATE["workflows"]
        if hit(w["title"], w.get("notes"), *(st["title"] for st in w.get("steps", [])))
    ]

    t = today()
    window_start = ms_of(t - timedelta(days=SEARCH_DAYS))
    window_end = ms_of(t + timedelta(days=SEARCH_DAYS + 1))
    events = [
        i for i in visible
        if i["kind"] == "event"
        and i["startMs"] < window_end and i["endMs"] > window_start
        and hit(i["summary"], i.get("location"), i.get("description"), cal_name(i))
    ]
    now = now_ms()
    upcoming = [i for i in events if i["endMs"] >= now]
    upcoming.sort(key=lambda i: i["startMs"])
    past = [i for i in events if i["endMs"] < now]
    past.sort(key=lambda i: i["startMs"], reverse=True)
    event_views = [item_view(i) for i in upcoming + past]

    tasks = [
        i for i in visible
        if i["kind"] == "task"
        and hit(i["summary"], i.get("description"), i.get("category"), cal_name(i))
    ]
    task_views = [item_view(i) for i in tasks]
    task_views.sort(key=lambda e: (1 if e.get("completed") else 0, e["startMs"]))

    all_events = event_views + task_views
    result = {"events": all_events[:SEARCH_LIMIT], "workflows": workflows}
    if len(all_events) > SEARCH_LIMIT:
        result["truncated"] = True
    return result


def calendars_response() -> dict:
    return {"configured": True, "calendars": STATE["calendars"], "errors": [], "primaryId": "conn-mock"}


def connections_response() -> dict:
    primary = next((c["id"] for c in STATE["connections"] if c["role"] == "primary"), None)
    return {"configured": bool(STATE["connections"]), "primaryId": primary,
            "connections": STATE["connections"]}


def set_primary(cid: str) -> None:
    for c in STATE["connections"]:
        c["role"] = "primary" if c["id"] == cid else "secondary"


def edit_connections(method: str, b: dict) -> None:
    """POST/PATCH/DELETE /api/settings wie die echte Route."""
    conns = STATE["connections"]
    if method == "POST":
        if not str(b.get("url", "")).strip():
            raise ApiError(400, "CalDAV-URL fehlt.")
        conn = connection(f"conn-{uuid.uuid4().hex[:6]}", b.get("name", ""), b["url"],
                          b.get("username", ""), "primary" if not conns else "secondary",
                          b.get("provider") or "generic")
        conns.append(conn)
    else:
        conn = next((c for c in conns if c["id"] == b.get("id")), None)
        if not conn:
            raise ApiError(400, "Verbindung nicht gefunden.")
        if method == "DELETE":
            conns.remove(conn)
            STATE["calendars"] = [c for c in STATE["calendars"] if c["connectionId"] != conn["id"]]
            if conn["role"] == "primary" and conns:
                set_primary(conns[0]["id"])
            return
        for key in ("name", "url", "username", "provider"):
            if key in b:
                conn[key] = b[key]
    if b.get("role") == "primary":
        set_primary(conn["id"])


def recompute_workflow(wf: dict) -> dict:
    steps = wf["steps"]
    done = sum(1 for s in steps if s["done"])
    wf["progress"] = done / len(steps) if steps else 0.0
    wf["activeStepId"] = next((s["id"] for s in steps if not s["done"]), None)
    wf["completedAt"] = now_ms() if steps and done == len(steps) else None
    wf["updatedAt"] = now_ms()
    return wf


def find_item(kind: str, cal: str, uid: str) -> dict | None:
    return next((i for i in STATE["items"]
                 if i["kind"] == kind and i["calendarId"] == cal and i["uid"] == uid), None)


def write_target(cal_id: str | None) -> str:
    if cal_id and cal_by_id(cal_id):
        return cal_id
    return next((c["id"] for c in STATE["calendars"] if c["isDefault"]), STATE["calendars"][0]["id"])


# ── HTTP ──────────────────────────────────────────────────────────────────

class ApiError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


class Handler(BaseHTTPRequestHandler):
    server_version = "HorizontMock/1.0"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # kompakt nach stderr (CI-Log)
        sys.stderr.write(f"[mock] {self.command} {self.path} → {args[1] if len(args) > 1 else ''}\n")

    def do_GET(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")

    def do_PATCH(self):
        self.dispatch("PATCH")

    def do_DELETE(self):
        self.dispatch("DELETE")

    def read_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length == 0:
            return None
        raw = self.rfile.read(length)
        try:
            return json.loads(raw)
        except ValueError:
            raise ApiError(400, "Ungültiger JSON-Body.")

    def send_json(self, status: int, payload, headers: dict | None = None):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def dispatch(self, method: str):
        parts = urlsplit(self.path)
        segs = [unquote(s) for s in parts.path.strip("/").split("/") if s]
        query = {k: v[-1] for k, v in parse_qs(parts.query).items()}
        try:
            body = self.read_body()
            with STATE_LOCK:
                if method != "GET" and segs[:1] == ["api"]:
                    STATE["requests"].append({"method": method, "path": parts.path, "body": body})
                result = route(method, segs, query, body)
            status, payload, headers = result if len(result) == 3 else (*result, None)
            self.send_json(status, payload, headers)
        except ApiError as e:
            self.send_json(e.status, {"error": e.message})
        except Exception as e:  # noqa: BLE001 – Mock soll nie hängen bleiben
            sys.stderr.write(f"[mock] Fehler: {e!r}\n")
            self.send_json(500, {"error": f"Mock-Fehler: {e}"})


def route(method: str, segs: list[str], query: dict, body):  # noqa: C901 – flache Routentabelle
    b = body or {}
    if segs == ["__reset"] and method == "POST":
        reset_state()
        return 200, {"ok": True}
    if segs == ["__fail"] and method == "POST":
        STATE["fail"] = True
        return 200, {"ok": True}
    if segs == ["__requests"] and method == "GET":
        return 200, STATE["requests"]
    if segs[:1] != ["api"]:
        raise ApiError(404, "Nicht gefunden.")
    p = segs[1:]
    if STATE.get("fail") and p[:1] != ["auth"] and p != ["health"]:
        raise ApiError(503, "Der Server antwortet gerade nicht.")

    # Auth
    if p == ["health"]:
        return 200, {"ok": True}
    if p == ["auth", "login"] and method == "POST":
        if b.get("username") != DEMO_USER["username"]:
            raise ApiError(401, f"Den Benutzer „{b.get('username')}“ gibt es nicht.")
        if b.get("password") != DEMO_PASSWORD:
            raise ApiError(401, "Das Passwort ist falsch.")
        return 200, {"ok": True, "user": DEMO_USER}, {"Set-Cookie": SESSION_COOKIE}
    if p == ["auth", "me"]:
        return 200, {"user": DEMO_USER}
    if p == ["auth", "logout"]:
        return 200, {"ok": True}

    # Events
    if p == ["events"] and method == "GET":
        if query.get("scope") == "archive":
            return 200, archive_response(query.get("monat"))
        if query.get("scope") == "month":
            return 200, calendar_month_response(query.get("monat"))
        if query.get("scope") == "search":
            return 200, search_response(query.get("q") or "")
        return 200, main_response()
    if p == ["events"] and method == "POST":
        if not str(b.get("summary", "")).strip():
            raise ApiError(400, "Titel fehlt.")
        all_day = bool(b.get("allDay", True))
        if all_day:
            if not b.get("dayKey"):
                raise ApiError(400, "Gültiges Startdatum erforderlich.")
            d = key_to_date(b["dayKey"])
            end_d = key_to_date(b["endDateKey"]) if b.get("endDateKey") else d
            start, end = ms_of(d), ms_of(end_d + timedelta(days=1))
        else:
            # wie die echte API (write.ts): Termine mit Uhrzeit brauchen endMs > startMs
            if b.get("startMs") is None:
                raise ApiError(400, "Gültige Startzeit erforderlich.")
            start = int(b["startMs"])
            if b.get("endMs") is None or int(b["endMs"]) <= start:
                raise ApiError(400, "Gültige Endzeit erforderlich (muss nach der Startzeit liegen).")
            end = int(b["endMs"])
        recurrence = b.get("recurrence")
        if recurrence not in (None, "daily", "weekly", "monthly", "yearly"):
            raise ApiError(400, "Ungültige Wiederholung.")
        item = {"kind": "event", "uid": f"ev-{uuid.uuid4().hex[:8]}",
                "calendarId": write_target(b.get("calendarId")), "summary": b["summary"].strip(),
                "startMs": start, "endMs": end, "recurrence": recurrence,
                "allDay": all_day, "location": b.get("location"), "description": b.get("description")}
        STATE["items"].append(item)
        return 201, item_view(item)
    if len(p) == 3 and p[0] == "events":
        item = find_item("event", p[1], p[2])
        if not item:
            raise ApiError(404, "Termin nicht gefunden.")
        if method == "DELETE":
            if item.get("recurrence"):
                raise ApiError(409, "Wiederholungstermine lassen sich nicht als Ganzes löschen.")
            STATE["items"].remove(item)
            return 200, {"ok": True}
        if method == "PATCH":
            if item.get("recurrence") and b.get("occurrenceMs") is None:
                raise ApiError(409, "Wiederholungstermin: occurrenceMs mitsenden.")
            old_all_day = bool(item["allDay"])
            if "summary" in b:
                item["summary"] = str(b["summary"]).strip()
            for key in ("location", "description"):
                if key in b:
                    item[key] = b[key]
            if "allDay" in b:
                item["allDay"] = bool(b["allDay"])
            all_day = bool(item["allDay"])
            if all_day:
                # Ganztägig: dayKey/endDateKey inclusive; fehlendes endDateKey
                # behält die bisherige Spanne (withPreservedEnd in icswriter.ts).
                if b.get("dayKey"):
                    start_date = key_to_date(b["dayKey"])
                    if b.get("endDateKey"):
                        end_excl = key_to_date(b["endDateKey"]) + timedelta(days=1)
                    elif old_all_day:
                        old_start = date_of_ms(item["startMs"])
                        old_end_excl = date_of_ms(item["endMs"])
                        span = max(1, (old_end_excl - old_start).days)
                        end_excl = start_date + timedelta(days=span)
                    else:
                        end_excl = start_date + timedelta(days=1)
                    item["startMs"], item["endMs"] = ms_of(start_date), ms_of(end_excl)
                elif b.get("endDateKey"):
                    start_date = date_of_ms(item["startMs"])
                    end_excl = key_to_date(b["endDateKey"]) + timedelta(days=1)
                    item["startMs"], item["endMs"] = ms_of(start_date), ms_of(end_excl)
            else:
                if b.get("startMs") is not None:
                    start_ms = int(b["startMs"])
                    if b.get("endMs") is not None:
                        end_ms = int(b["endMs"])
                    else:
                        old_duration = item["endMs"] - item["startMs"]
                        duration = old_duration if old_duration > 0 else 3_600_000
                        end_ms = start_ms + duration
                    item["startMs"], item["endMs"] = start_ms, end_ms
                elif b.get("endMs") is not None:
                    item["endMs"] = int(b["endMs"])
            return 200, item_view(item)

    # Tasks
    if p == ["tasks"] and method == "POST":
        if not str(b.get("summary", "")).strip():
            raise ApiError(400, "Aufgabentitel darf nicht leer sein.")
        # wie createTask in write.ts: ohne Angabe gilt heute, „none“ bleibt ohne Fälligkeit.
        due = b.get("due")
        if due is None:
            due_key, due_ms = day_key(today()), None
        elif due.get("kind") == "date":
            due_key, due_ms = due.get("key"), None
        elif due.get("kind") == "time":
            due_key = None
            due_ms = int(due["ms"]) if due.get("ms") is not None else None
        else:
            due_key, due_ms = None, None
        item = {"kind": "task", "uid": f"task-{uuid.uuid4().hex[:8]}",
                "calendarId": write_target(b.get("calendarId")), "summary": b["summary"].strip(),
                "dueKey": due_key, "dueMs": due_ms,
                "category": b.get("category"), "completed": False, "completedAt": None,
                "description": b.get("description")}
        STATE["items"].append(item)
        v = item_view(item)
        cal = cal_by_id(item["calendarId"])
        return 201, {
            "id": v["id"], "uid": item["uid"], "calendarId": item["calendarId"],
            "calendarName": cal["name"], "calendarColor": cal["color"],
            "summary": item["summary"], "description": item["description"],
            "completed": False, "completedAt": None, "dueKey": item["dueKey"],
            "dueMs": item["dueMs"],
            "category": item["category"], "categoryColor": category_color(item["category"]),
            "overdue": False, "priority": None,
        }
    if len(p) == 3 and p[0] == "tasks":
        item = find_item("task", p[1], p[2])
        if not item:
            raise ApiError(404, "Aufgabe nicht gefunden.")
        if method == "DELETE":
            STATE["items"].remove(item)
            return 200, {"ok": True}
        if method == "PATCH":
            if "completed" in b:
                item["completed"] = bool(b["completed"])
                item["completedAt"] = now_ms() if item["completed"] else None
            if "summary" in b:
                item["summary"] = str(b["summary"]).strip()
            if "description" in b:
                item["description"] = b["description"]
            if "category" in b:
                item["category"] = b["category"]
            if "due" in b and isinstance(b["due"], dict):
                due = b["due"]
                kind = due.get("kind")
                if kind == "none":
                    item["dueKey"] = None
                    item["dueMs"] = None
                elif kind == "date":
                    item["dueKey"] = due.get("key")
                    item["dueMs"] = None
                elif kind == "time":
                    item["dueKey"] = None
                    item["dueMs"] = int(due["ms"]) if due.get("ms") is not None else None
            return 200, {"ok": True}

    # Workflows
    if p == ["workflows"] and method == "GET":
        return 200, STATE["workflows"]
    if p == ["workflows"] and method == "POST":
        ts = now_ms()
        wf = {"id": f"wf-{uuid.uuid4().hex[:8]}", "title": str(b.get("title", "")).strip(),
              "notes": "", "createdAt": ts, "updatedAt": ts, "completedAt": None,
              "activeStepId": None, "progress": 0.0,
              "steps": [{"id": f"step-{uuid.uuid4().hex[:8]}", "title": s, "done": False,
                         "completedAt": None} for s in b.get("steps", []) if str(s).strip()]}
        STATE["workflows"].append(recompute_workflow(wf))
        return 201, wf
    if len(p) >= 2 and p[0] == "workflows":
        wf = next((w for w in STATE["workflows"] if w["id"] == p[1]), None)
        if not wf:
            raise ApiError(404, "Workflow nicht gefunden.")
        if len(p) == 2 and method == "DELETE":
            STATE["workflows"].remove(wf)
            return 200, {"ok": True}
        if len(p) == 2 and method == "PATCH":
            for key in ("title", "notes"):
                if key in b:
                    wf[key] = b[key]
            return 200, recompute_workflow(wf)
        if p[2:] == ["reset"] and method == "POST":
            for s in wf["steps"]:
                s["done"], s["completedAt"] = False, None
            return 200, recompute_workflow(wf)
        if p[2:] == ["steps"] and method == "POST":
            wf["steps"].append({"id": f"step-{uuid.uuid4().hex[:8]}", "title": b.get("title", ""),
                                "done": False, "completedAt": None})
            return 200, recompute_workflow(wf)
        if len(p) == 4 and p[2] == "steps":
            step = next((s for s in wf["steps"] if s["id"] == p[3]), None)
            if not step:
                raise ApiError(404, "Schritt nicht gefunden.")
            if method == "DELETE":
                wf["steps"].remove(step)
            elif method == "PATCH":
                if "done" in b:
                    step["done"] = bool(b["done"])
                    step["completedAt"] = now_ms() if step["done"] else None
                if "title" in b:
                    step["title"] = b["title"]
            return 200, recompute_workflow(wf)

    # Kalender
    if p == ["calendars"] and method == "GET":
        return 200, calendars_response()
    if p == ["calendars"] and method == "POST":
        cal = calendar(f"cal-{uuid.uuid4().hex[:6]}", b.get("name", "Neu"), b.get("color") or "#7c3aed",
                       False, len(STATE["calendars"]))
        conn = next((c for c in STATE["connections"] if c["id"] == b.get("connectionId")), None)
        if conn:
            cal["connectionId"], cal["connectionName"] = conn["id"], conn["name"]
        STATE["calendars"].append(cal)
        return 201, cal
    if len(p) == 2 and p[0] == "calendars":
        cal = cal_by_id(p[1])
        if not cal:
            raise ApiError(404, "Kalender nicht gefunden.")
        if method == "DELETE":
            if b.get("name") != cal["name"]:
                raise ApiError(400, "Name stimmt nicht überein.")
            STATE["calendars"].remove(cal)
            STATE["items"] = [i for i in STATE["items"] if i["calendarId"] != cal["id"]]
            return 200, {"ok": True}
        if method == "PATCH":
            if b.get("isDefault"):
                for c in STATE["calendars"]:
                    c["isDefault"] = False
            for key in ("hidden", "isDefault", "order", "colorOverride", "name", "writeDisabled"):
                if key in b:
                    cal[key] = b[key]
            if b.get("color"):
                cal["color"] = cal["colorOverride"] = b["color"]
            cal["writable"] = not cal["writeDisabled"]
            return 200, cal

    # Kategorien
    if p == ["categories"]:
        if method == "POST":
            STATE["categories"] = [{"name": c["name"], "color": c["color"]} for c in b.get("categories", [])]
        return 200, {"categories": STATE["categories"]}

    # Einstellungen (CalDAV-Verbindungen)
    if p == ["settings"]:
        if method != "GET":
            edit_connections(method, b)
        return 200, connections_response()
    if p == ["settings", "presets"]:
        return 200, {"presets": [{
            "id": "generic", "label": "CalDAV (allgemein)", "url": "", "usernameLabel": "Benutzername",
            "hint": "Mock-Vorlage", "supportsCalendarCreation": True,
        }]}
    if p == ["settings", "test"] and method == "POST":
        return 200, {"ok": True, "eventCount": len(STATE["items"]), "calendars": [
            {k: c[k] for k in ("id", "name", "color", "url", "connectionName")} for c in STATE["calendars"]
        ]}

    # Benachrichtigungen
    if p == ["notify"]:
        if method == "POST":
            STATE["notify"].update({k: v for k, v in b.items() if k in STATE["notify"]})
        return 200, STATE["notify"]
    if p == ["notify", "test"] and method == "POST":
        return 200, {"ok": True, "status": 200, "outcome": "accepted"}
    if p == ["notify", "send"] and method == "POST":
        return 200, {"ok": True, "skipped": False, "status": 200, "outcome": "accepted"}

    # API-Token
    if p == ["token"]:
        if method == "POST":
            return 200, {"token": "hz_mock_token_nur_fuer_tests", "createdAt": now_ms()}
        if method == "DELETE":
            return 200, {"ok": True}
        return 200, {"hasToken": False, "createdAt": None, "lastUsedAt": None}

    # Fehler melden (echter Server legt ein Forgejo-Issue an)
    if p == ["feedback"] and method == "POST":
        if not str(b.get("description", "")).strip():
            raise ApiError(400, "Beschreibung fehlt.")
        index = 100 + len(STATE["feedback"])
        STATE["feedback"].append(b)
        return 201, {"ok": True, "index": index, "url": f"https://forgejo.invalid/horizont/issues/{index}"}

    raise ApiError(404, f"Mock kennt {method} /{'/'.join(segs)} nicht.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    sys.stderr.write(f"[mock] Horizont-Mock läuft auf http://{args.host}:{args.port}\n")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
