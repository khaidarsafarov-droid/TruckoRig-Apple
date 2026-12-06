#!/usr/bin/env python3
"""Print the UDID of an available iPhone simulator.

The paywall PNG is rendered at 430×932 points @3x (1290×2796), so the simulator's
own framebuffer does not have to be that size. Prefer a Pro Max when one is installed.
"""

from __future__ import annotations

import json
import subprocess
import sys


def version_key(version: str) -> tuple[int, ...]:
    parts: list[int] = []
    for piece in version.split("."):
        digits = "".join(ch for ch in piece if ch.isdigit())
        parts.append(int(digits) if digits else 0)
    return tuple(parts)


def main() -> int:
    completed = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        check=True,
        text=True,
        capture_output=True,
    )
    devices = json.loads(completed.stdout).get("devices", {})
    candidates: list[tuple[int, tuple[int, ...], str, str]] = []
    for runtime, entries in devices.items():
        if "iOS" not in runtime:
            continue
        version = runtime.split("iOS-")[-1].replace("-", ".")
        for device in entries:
            if not device.get("isAvailable", True):
                continue
            name = str(device.get("name", ""))
            if not name.startswith("iPhone"):
                continue
            score = 1
            if "Pro Max" in name:
                score = 3
            elif "Plus" in name or "Pro" in name:
                score = 2
            candidates.append((score, version_key(version), name, str(device["udid"])))
    if not candidates:
        print("No available iPhone simulator", file=sys.stderr)
        return 1
    candidates.sort()
    _, _, name, udid = candidates[-1]
    print(f"Using {name} ({udid})", file=sys.stderr)
    print(udid)
    return 0


if __name__ == "__main__":
    sys.exit(main())
