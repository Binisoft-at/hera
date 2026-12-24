#!/usr/bin/env python3
"""Prints which capabilities Hera's App IDs have in the developer account. Read-only: it only sends GET requests.

An entitlement may only go into the app once its capability is on the App ID; otherwise signing fails and no build
reaches TestFlight. Missing ones are listed at the end.

env: ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 (or ASC_KEY_PATH)
"""
import os
import re
import subprocess
import sys

ci = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ci")
sys.path.insert(0, ci)
import asc  # noqa: E402

# What the plans need besides what is signed today.
WANTED = {"": ["HEALTHKIT", "ASSOCIATED_DOMAINS"], ".watchkitapp": ["HEALTHKIT"]}


def main():
    if not asc.has_key():
        sys.exit("ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 are needed (repository secrets).")
    app = subprocess.run([sys.executable, os.path.join(ci, "xcconfig.py"), "APP_BUNDLE_ID"],
                         capture_output=True, text=True, check=True).stdout.strip()
    # The filter also matches parts of an identifier, so other apps are sorted out here.
    found, _ = asc.get_all("/bundleIds", {"filter[identifier]": app, "limit": "200"})
    ours = {b["attributes"]["identifier"]: b for b in found
            if re.fullmatch(re.escape(app) + r"(\..+)?", b["attributes"]["identifier"])}
    has = {}
    for name, record in sorted(ours.items()):
        capabilities, _ = asc.get_all(f"/bundleIds/{record['id']}/bundleIdCapabilities")
        has[name] = sorted(c["attributes"]["capabilityType"] for c in capabilities)
        print(f"{name}: {', '.join(has[name]) or 'nothing'}")
    print()
    for suffix, wanted in WANTED.items():
        name = app + suffix
        for capability in wanted:
            state = "yes" if capability in has.get(name, []) else "NO" if name in has else "NO (no such App ID)"
            print(f"{capability} on {name}: {state}")


main()
