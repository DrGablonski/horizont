#!/usr/bin/env python3
"""Wählt aus `xcrun simctl list devices available -j` (stdin) das passende
Simulator-Gerät mit der neuesten iOS-Version und gibt dessen UDID aus.

    xcrun simctl list devices available -j | python3 tests/apple/pick_simulator.py iPhone
"""

import json
import re
import sys


def main() -> None:
    family = sys.argv[1] if len(sys.argv) > 1 else "iPhone"
    devices = json.load(sys.stdin)["devices"]
    best = None
    for runtime, entries in devices.items():
        match = re.search(r"iOS-(\d+)-(\d+)", runtime)
        if not match:
            continue
        version = (int(match[1]), int(match[2]))
        for dev in entries:
            if not dev["name"].startswith(family):
                continue
            # Bei gleicher iOS-Version: kürzester Name (Basismodell statt „Pro Max“).
            key = (version, -len(dev["name"]))
            if best is None or key > best[0]:
                best = (key, dev["udid"], dev["name"])
    if best is None:
        sys.exit(f"Kein {family}-Simulator gefunden")
    (major, minor), _ = best[0]
    print(f"Simulator: {best[2]} (iOS {major}.{minor})", file=sys.stderr)
    print(best[1])


if __name__ == "__main__":
    main()
