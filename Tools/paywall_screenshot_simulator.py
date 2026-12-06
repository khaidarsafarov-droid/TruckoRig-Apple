#!/usr/bin/env python3
"""Boot an iPhone simulator whose screen is exactly 1290×2796 and print its UDID.

App Store 6.7-inch screenshots are 1290×2796 (iPhone 14 Pro Max, 15 Plus, 15 Pro Max,
16 Plus). Newer Pro Max phones are 1320×2868, so the name alone is not enough: each
candidate is booted and measured.
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

# Prefer phones that have historically been 1290×2796. Anything else is measured and skipped.
PREFERRED = (
    "iPhone 16 Plus",
    "iPhone 17 Plus",
    "iPhone 18 Plus",
    "iPhone 15 Pro Max",
    "iPhone 15 Plus",
    "iPhone 14 Pro Max",
    "iPhone 17 Pro Max",
    "iPhone 16 Pro Max",
    "iPhone 18 Pro Max",
)

WIDTH = 1290
HEIGHT = 2796


def run(args: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, check=check, text=True, capture_output=True)


def simctl_json(kind: str) -> dict:
    completed = run(["xcrun", "simctl", "list", kind, "available", "-j"])
    return json.loads(completed.stdout)


def version_key(version: str) -> tuple[int, ...]:
    parts: list[int] = []
    for piece in version.split("."):
        digits = "".join(ch for ch in piece if ch.isdigit())
        parts.append(int(digits) if digits else 0)
    return tuple(parts)


def latest_ios_runtime(runtimes: list[dict]) -> dict:
    ios = [item for item in runtimes if item.get("isAvailable") and "iOS" in item.get("name", "")]
    if not ios:
        raise SystemExit("No available iOS simulator runtime")
    stable = [item for item in ios if "beta" not in item.get("name", "").lower()]
    pool = stable or ios
    pool.sort(key=lambda item: version_key(str(item.get("version", "0"))))
    return pool[-1]


def device_types_by_name(types: list[dict]) -> dict[str, str]:
    found: dict[str, str] = {}
    for item in types:
        name = item.get("name", "")
        identifier = item.get("identifier", "")
        if name and identifier:
            found[name] = identifier
    return found


def existing_udid(devices: dict, name: str) -> str | None:
    matches: list[tuple[tuple[int, ...], str]] = []
    for runtime, entries in devices.items():
        if "iOS" not in runtime:
            continue
        version = runtime.split("iOS-")[-1].replace("-", ".")
        for device in entries:
            if device.get("name") == name and device.get("isAvailable", True):
                matches.append((version_key(version), str(device["udid"])))
    if not matches:
        return None
    matches.sort()
    return matches[-1][1]


def pixels(path: Path) -> tuple[int, int]:
    completed = run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)])
    width = height = 0
    for line in completed.stdout.splitlines():
        if "pixelWidth:" in line:
            width = int(line.split(":")[1].strip())
        if "pixelHeight:" in line:
            height = int(line.split(":")[1].strip())
    return width, height


def boot_and_measure(udid: str) -> tuple[int, int]:
    run(["xcrun", "simctl", "shutdown", udid], check=False)
    erase = run(["xcrun", "simctl", "erase", udid], check=False)
    if erase.returncode != 0:
        print(erase.stderr, file=sys.stderr)
        raise RuntimeError(f"could not erase {udid}")
    run(["xcrun", "simctl", "boot", udid], check=False)
    run(["xcrun", "simctl", "bootstatus", udid, "-b"])
    # Screenshot needs the Simulator app on GitHub's macOS runners.
    run(["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", udid], check=False)
    with tempfile.TemporaryDirectory() as tmp:
        shot = Path(tmp) / "probe.png"
        last = run(["xcrun", "simctl", "io", udid, "screenshot", str(shot)], check=False)
        if last.returncode != 0 or not shot.is_file():
            print(last.stderr, file=sys.stderr)
            time.sleep(3)
            run(["xcrun", "simctl", "io", udid, "screenshot", str(shot)])
        return pixels(shot)


def create_device(name: str, device_type: str, runtime: str) -> str:
    completed = run(["xcrun", "simctl", "create", name, device_type, runtime])
    return completed.stdout.strip()


def main() -> int:
    types = device_types_by_name(simctl_json("devicetypes").get("devicetypes", []))
    devices = simctl_json("devices").get("devices", {})
    runtime = latest_ios_runtime(simctl_json("runtimes").get("runtimes", []))
    runtime_id = str(runtime["identifier"])
    print(f"Using runtime {runtime.get('name')} ({runtime_id})", file=sys.stderr)

    created: list[str] = []
    tried: list[str] = []
    for name in PREFERRED:
        device_type = types.get(name)
        if device_type is None and existing_udid(devices, name) is None:
            print(f"skip {name}: no device type", file=sys.stderr)
            continue
        udid = existing_udid(devices, name)
        made = False
        if udid is None:
            if device_type is None:
                continue
            udid = create_device(name, device_type, runtime_id)
            created.append(udid)
            made = True
            print(f"created {name} {udid}", file=sys.stderr)
        else:
            print(f"reusing {name} {udid}", file=sys.stderr)
        try:
            width, height = boot_and_measure(udid)
        except (subprocess.CalledProcessError, RuntimeError) as error:
            print(f"{name} failed to boot: {error}", file=sys.stderr)
            if made:
                run(["xcrun", "simctl", "delete", udid], check=False)
            continue
        tried.append(f"{name} {width}x{height}")
        print(f"measured {name} {width}x{height}", file=sys.stderr)
        if width == WIDTH and height == HEIGHT:
            print(udid)
            return 0
        run(["xcrun", "simctl", "shutdown", udid], check=False)
        if made:
            run(["xcrun", "simctl", "delete", udid], check=False)

    print("No simulator framebuffer is 1290×2796.", file=sys.stderr)
    for line in tried:
        print(line, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
