#!/usr/bin/env python3
"""Point the UI test target in an xctestrun at the billing StoreKit configuration.

`xcodebuild build-for-testing` records the scheme Test action's StoreKit file on the
test target as StoreKitConfigurationFilePath. `test-without-building` only reads that
file. This fills the key when the build step left it out, and replaces a path that
does not exist. A path xcodebuild still has to expand is left alone.
"""

from __future__ import annotations

import os
import plistlib
import sys


def path_is_usable(value: object) -> bool:
    if not isinstance(value, str) or not value:
        return False
    if "__TEST" in value:
        return True
    return os.path.isfile(value)


def iter_targets(data: dict) -> list[dict]:
    configs = data.get("TestConfigurations")
    if isinstance(configs, list):
        found: list[dict] = []
        for config in configs:
            if not isinstance(config, dict):
                continue
            targets = config.get("TestTargets")
            if isinstance(targets, list):
                found.extend(target for target in targets if isinstance(target, dict))
        return found
    # Version 1: each top-level test target is its own dictionary.
    return [
        value
        for value in data.values()
        if isinstance(value, dict) and "TestBundlePath" in value
    ]


def is_ui_test(target: dict) -> bool:
    name = str(target.get("BlueprintName", ""))
    if name.endswith("UITests"):
        return True
    bundle = str(target.get("TestBundlePath", ""))
    return "UITests.xctest" in bundle or "UITests-Runner" in bundle


def attach(data: dict, storekit_path: str) -> int:
    """Writes the configuration path onto every UI test target that needs it.

    Returns how many targets were updated.
    """
    updated = 0
    for target in iter_targets(data):
        if not is_ui_test(target):
            continue
        if path_is_usable(target.get("StoreKitConfigurationFilePath")):
            continue
        target["StoreKitConfigurationFilePath"] = storekit_path
        updated += 1
    return updated


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print("Usage: attach_storekit_config.py XCTESTRUN STOREKIT", file=sys.stderr)
        return 2
    xctestrun = argv[1]
    storekit = os.path.abspath(argv[2])
    if not os.path.isfile(storekit):
        print(f"::error::StoreKit configuration is missing: {storekit}", file=sys.stderr)
        return 1
    with open(xctestrun, "rb") as handle:
        data = plistlib.load(handle)
    if not isinstance(data, dict):
        print(f"::error::Unexpected xctestrun shape: {xctestrun}", file=sys.stderr)
        return 1
    ui_targets = [target for target in iter_targets(data) if is_ui_test(target)]
    if not ui_targets:
        print(f"::error::No UI test target in {xctestrun}", file=sys.stderr)
        return 1
    updated = attach(data, storekit)
    if updated:
        with open(xctestrun, "wb") as handle:
            plistlib.dump(data, handle)
        print(f"StoreKit configuration for UI tests: {storekit}")
    else:
        print("UI test target already has a StoreKit configuration path")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
