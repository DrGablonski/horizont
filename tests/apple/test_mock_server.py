#!/usr/bin/env python3
"""Gezielte Tests für den Apple-Mock (tests/apple/mock_server.py).

Prüft die im Mock nachgebildete Logik aus src/server/lib/{panels,write}.ts:
Fälligkeit bei Neuanlage, Überfälliges/Undatiertes bei „Heute“, erledigte
Aufgaben in Haupt- und Monatsansicht, mehrtägige Termine sowie das
Suchergebnis-Limit. Nur Python-Standardbibliothek, echte HTTP-Aufrufe gegen
einen im Thread gestarteten Mock.
"""

from __future__ import annotations

import importlib.util
import json
import sys
import threading
import unittest
from datetime import date, timedelta
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

_MODULE_PATH = Path(__file__).with_name("mock_server.py")
_spec = importlib.util.spec_from_file_location("mock_server_under_test", _MODULE_PATH)
mock = importlib.util.module_from_spec(_spec)
sys.modules["mock_server_under_test"] = mock
_spec.loader.exec_module(mock)


class QuietHandler(mock.Handler):
    def log_message(self, fmt, *args):
        return None


def today() -> date:
    return mock.today()


def key(d: date) -> str:
    return d.isoformat()


def occurrences(payload: dict, uid: str) -> list[tuple[str, dict]]:
    """Alle Tagesgruppen (Hauptansicht/Archiv/Monat), in denen uid steht."""
    groups = payload.get("days")
    if groups is None:
        groups = [day for panel in payload["panels"] for day in panel["days"]]
    found = []
    for group in groups:
        for entry in group["events"]:
            if entry["uid"] == uid:
                found.append((group["dayKey"], entry))
    return found


class MockServerTests(unittest.TestCase):
    def setUp(self):
        self.server = mock.ThreadingHTTPServer(("127.0.0.1", 0), QuietHandler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"
        status, _ = self.request("POST", "/__reset")
        self.assertEqual(status, 200)

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)

    def request(self, method: str, path: str, body: dict | None = None) -> tuple[int, dict]:
        data = json.dumps(body).encode("utf-8") if body is not None else None
        headers = {"Content-Type": "application/json"} if data is not None else {}
        req = Request(self.base + path, data=data, headers=headers, method=method)
        try:
            with urlopen(req, timeout=5) as response:
                raw = response.read()
                return response.status, json.loads(raw) if raw else None
        except HTTPError as error:
            raw = error.read()
            return error.code, json.loads(raw) if raw else None

    def get_events(self, **params) -> tuple[int, dict]:
        return self.request("GET", "/api/events?" + urlencode(params))

    def append_item(self, item: dict) -> None:
        with mock.STATE_LOCK:
            mock.STATE["items"].append(item)

    # ── Bestehende iPhone/iPad/Mac-Fixtures ──────────────────────────────

    def test_fixture_fuer_bestehende_apps(self):
        t = today()
        status, main = self.get_events(scope="main")
        self.assertEqual(status, 200)
        zahnarzt = occurrences(main, "ev-zahnarzt")
        self.assertTrue(zahnarzt)
        self.assertEqual(zahnarzt[0][0], key(t))
        steuer = occurrences(main, "task-steuer")
        self.assertTrue(steuer)
        self.assertEqual(steuer[0][0], key(t))
        meeting = occurrences(main, "ev-meeting")
        self.assertTrue(meeting)
        self.assertEqual(meeting[0][0], key(t + timedelta(days=1)))

        status, archive = self.get_events(scope="archive")
        self.assertEqual(status, 200)
        self.assertEqual(archive["eventCount"], 1)
        self.assertEqual(archive["rangeEnd"], key(t - timedelta(days=14)))
        titles = [e["summary"] for day in archive["days"] for e in day["events"]]
        self.assertIn("Altes Projekttreffen", titles)

    # ── write.ts: Fälligkeit bei Neuanlage ───────────────────────────────

    def test_aufgabe_ohne_faelligkeit_bekommt_heute(self):
        t = today()
        for body in (
            {"summary": "Aufgabe ohne Fälligkeit", "calendarId": "cal-privat"},
            {"summary": "Aufgabe ausdrücklich ohne Fälligkeit", "calendarId": "cal-privat",
             "due": {"kind": "none"}},
        ):
            status, created = self.request("POST", "/api/tasks", body)
            self.assertEqual(status, 201)
            self.assertEqual(created["dueKey"], key(t))
            self.assertIsNone(created["dueMs"])

            status, main = self.get_events(scope="main")
            self.assertEqual(status, 200)
            found = occurrences(main, created["uid"])
            self.assertEqual({day for day, _ in found}, {key(t)})
            self.assertFalse(found[0][1]["overdue"])
            self.assertEqual(found[0][1]["dueKey"], key(t))

    # ── panels.ts: Überfälliges und Undatiertes wandert nach „Heute“ ─────

    def test_ueberfaellige_und_undatierte_aufgaben_bei_heute(self):
        t = today()
        old_due = t - timedelta(days=3)
        status, created = self.request("POST", "/api/tasks", {
            "summary": "Überfällige Aufgabe", "calendarId": "cal-privat",
            "due": {"kind": "date", "key": key(old_due)},
        })
        self.assertEqual(status, 201)
        status, main = self.get_events(scope="main")
        self.assertEqual(status, 200)
        found = occurrences(main, created["uid"])
        self.assertEqual({day for day, _ in found}, {key(t)})
        self.assertTrue(found[0][1]["overdue"])

        # Undatierte offene Aufgabe aus der Fixture steht ebenfalls bei „Heute“.
        milch = occurrences(main, "task-milch")
        self.assertEqual({day for day, _ in milch}, {key(t)})
        self.assertFalse(milch[0][1]["overdue"])

        # Ohne Fälligkeit (PATCH „none“) bleibt sie ungeplant bei „Heute“.
        status, updated = self.request(
            "PATCH", f"/api/tasks/cal-privat/{created['uid']}", {"due": {"kind": "none"}})
        self.assertEqual(status, 200)
        self.assertTrue(updated["ok"])
        status, main = self.get_events(scope="main")
        found = occurrences(main, created["uid"])
        self.assertEqual({day for day, _ in found}, {key(t)})
        self.assertFalse(found[0][1]["overdue"])
        self.assertIsNone(found[0][1]["dueKey"])

    # ── panels.ts: Erledigte raus aus der Hauptansicht, im Monat am Tag ──

    def test_erledigte_aufgabe_hauptansicht_und_monatskalender(self):
        t = today()
        status, created = self.request("POST", "/api/tasks", {
            "summary": "Erledigte Aufgabe", "calendarId": "cal-privat",
            "due": {"kind": "date", "key": key(t - timedelta(days=5))},
        })
        self.assertEqual(status, 201)
        status, _ = self.request(
            "PATCH", f"/api/tasks/cal-privat/{created['uid']}", {"completed": True})
        self.assertEqual(status, 200)

        status, main = self.get_events(scope="main")
        self.assertEqual(status, 200)
        self.assertEqual(occurrences(main, created["uid"]), [])

        status, month = self.get_events(scope="month", monat=mock.month_key(t))
        self.assertEqual(status, 200)
        found = occurrences(month, created["uid"])
        self.assertEqual({day for day, _ in found}, {key(t)})
        self.assertTrue(found[0][1]["completed"])
        self.assertIsNotNone(found[0][1]["completedAt"])
        self.assertEqual(found[0][1]["dueKey"], key(t))

        # Auch im Archiv ersetzt der Erledigungstag den alten Fälligkeitstag.
        completion_day = t - timedelta(days=20)
        done_uid = "task-archiv-erledigt"
        self.append_item({
            "kind": "task", "uid": done_uid, "calendarId": "cal-privat",
            "summary": "Archiviert erledigt", "dueKey": key(t - timedelta(days=60)),
            "dueMs": None, "category": None, "completed": True,
            "completedAt": mock.ms_of(completion_day, hour=12), "description": None,
        })
        status, archive = self.get_events(
            scope="archive", monat=mock.month_key(completion_day))
        self.assertEqual(status, 200)
        archive_found = occurrences(archive, done_uid)
        self.assertEqual({day for day, _ in archive_found}, {key(completion_day)})

    # ── panels.ts: Mehrtags-Termine (Start/Ende) ─────────────────────────

    def test_mehrtagsermine_in_allen_tagen_und_beim_bearbeiten(self):
        t = today()
        status, created = self.request("POST", "/api/events", {
            "summary": "Mehrtägiger Termin", "calendarId": "cal-privat",
            "allDay": True, "dayKey": key(t), "endDateKey": key(t + timedelta(days=2)),
        })
        self.assertEqual(status, 201)

        status, main = self.get_events(scope="main")
        self.assertEqual(status, 200)
        expected = {key(t), key(t + timedelta(days=1)), key(t + timedelta(days=2))}
        self.assertEqual({day for day, _ in occurrences(main, created["uid"])}, expected)

        # Zeittermin über Mitternacht erscheint an beiden Tagen.
        cross_start = mock.ms_of(t, hour=23)
        cross_end = mock.ms_of(t + timedelta(days=1), hour=1)
        status, crossed = self.request("POST", "/api/events", {
            "summary": "Termin über Mitternacht", "calendarId": "cal-privat",
            "allDay": False, "dayKey": key(t), "startMs": cross_start, "endMs": cross_end,
        })
        self.assertEqual(status, 201)
        status, main = self.get_events(scope="main")
        self.assertEqual({
            day for day, _ in occurrences(main, crossed["uid"])
        }, {key(t), key(t + timedelta(days=1))})

        # Ganztags in einem frei gewählten Monat: alle drei Tage im Raster.
        future_month = date(t.year + (t.month + 6 - 1) // 12, (t.month + 6 - 1) % 12 + 1, 1)
        d0 = date(future_month.year, future_month.month, 10)
        status, month_event = self.request("POST", "/api/events", {
            "summary": "Monats-Mehrtagstermin", "calendarId": "cal-privat",
            "allDay": True, "dayKey": key(d0), "endDateKey": key(d0 + timedelta(days=2)),
        })
        self.assertEqual(status, 201)
        status, month = self.get_events(scope="month", monat=mock.month_key(future_month))
        self.assertEqual(status, 200)
        self.assertEqual({
            day for day, _ in occurrences(month, month_event["uid"])
        }, {key(d0), key(d0 + timedelta(days=1)), key(d0 + timedelta(days=2))})

        # Bearbeiten: nur dayKey verschiebt und behält die Spanne (3 Tage).
        status, updated = self.request(
            "PATCH", f"/api/events/cal-privat/{created['uid']}", {
                "summary": "Mehrtägiger Termin", "allDay": True,
                "dayKey": key(t + timedelta(days=1)),
            })
        self.assertEqual(status, 200)
        self.assertEqual(updated["startMs"], mock.ms_of(t + timedelta(days=1)))
        self.assertEqual(updated["endMs"], mock.ms_of(t + timedelta(days=4)))
        status, main = self.get_events(scope="main")
        self.assertEqual({
            day for day, _ in occurrences(main, created["uid"])
        }, {key(t + timedelta(days=1)), key(t + timedelta(days=2)),
            key(t + timedelta(days=3))})

        # Explizites endDateKey schneidet die Spanne auf zwei Tage.
        status, updated = self.request(
            "PATCH", f"/api/events/cal-privat/{created['uid']}", {
                "summary": "Mehrtägiger Termin", "allDay": True,
                "dayKey": key(t + timedelta(days=1)), "endDateKey": key(t + timedelta(days=2)),
            })
        self.assertEqual(status, 200)
        self.assertEqual(updated["endMs"], mock.ms_of(t + timedelta(days=3)))
        status, main = self.get_events(scope="main")
        self.assertEqual({
            day for day, _ in occurrences(main, created["uid"])
        }, {key(t + timedelta(days=1)), key(t + timedelta(days=2))})

    # ── panels.ts: Suche höchstens 200 Treffer + truncated ───────────────

    def test_suche_bei_200_abschneiden_und_truncated(self):
        t = today()
        start_ms = mock.ms_of(t, hour=12)
        total = 205
        with mock.STATE_LOCK:
            for i in range(total):
                mock.STATE["items"].append({
                    "kind": "event", "uid": f"such-{i:03d}", "calendarId": "cal-privat",
                    "summary": f"Spielwiese Suche {i}", "startMs": start_ms + i * 60_000,
                    "endMs": start_ms + i * 60_000 + 30_000, "allDay": False,
                    "location": None, "description": None,
                })
        status, result = self.get_events(scope="search", q="Spielwiese")
        self.assertEqual(status, 200)
        self.assertEqual(len(result["events"]), 200)
        self.assertIs(result["truncated"], True)

        status, _ = self.request("POST", "/__reset")
        self.assertEqual(status, 200)
        with mock.STATE_LOCK:
            for i in range(200):
                mock.STATE["items"].append({
                    "kind": "event", "uid": f"genau-{i:03d}", "calendarId": "cal-privat",
                    "summary": f"Randfall Genauigkeit {i}", "startMs": start_ms + i * 60_000,
                    "endMs": start_ms + i * 60_000 + 30_000, "allDay": False,
                    "location": None, "description": None,
                })
        status, result = self.get_events(scope="search", q="Randfall")
        self.assertEqual(status, 200)
        self.assertEqual(len(result["events"]), 200)
        self.assertNotIn("truncated", result)


if __name__ == "__main__":
    unittest.main(verbosity=2)
