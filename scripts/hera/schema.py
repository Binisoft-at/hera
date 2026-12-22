#!/usr/bin/env python3
"""Writes cloudkit/schema.ckdb from the synced models, so the two can't drift apart.

    scripts/hera/schema.py          write the file
    scripts/hera/schema.py --check  only compare (used by the check script)

Production only accepts additions: never rename or remove a field in SyncedModels.swift once it is deployed."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "App/Sources/Store/SyncedModels.swift"
SCHEMA = ROOT / "cloudkit/schema.ckdb"
TYPES = {"UUID": "STRING", "String": "STRING", "Double": "DOUBLE", "Int": "INT64", "Bool": "INT64", "Date": "TIMESTAMP"}
SYSTEM = [('"___createTime"', "TIMESTAMP"), ('"___createdBy"', "REFERENCE"), ('"___etag"', "STRING"), ('"___modTime"', "TIMESTAMP"),
          ('"___modifiedBy"', "REFERENCE")]
HEADER = """// Hera – CloudKit schema of iCloud.at.binisoft.hera (SwiftData mirroring: CD_ prefix, one record type per @Model,
// binary data as BYTES plus a CD_<name>_ckAsset ASSET for large values).
//
// Made by scripts/hera/schema.py from App/Sources/Store/SyncedModels.swift. Nothing in here comes from Apple Health;
// those models are device-only and never reach iCloud. CD_Folder and CD_Item are unused leftovers of the template that
// CloudKit no longer lets go. Order on every change of a synced model:
//   1. scripts/hera/schema.py   2. Actions → CloudKit schema (imports into Development)
//   3. CloudKit Console → Deploy Schema Changes to Production   4. then the TestFlight build.
"""


def fields(body: str):
    found = [("CD_entityName", "STRING")]
    for name, kind in re.findall(r"^\s+(?:@Attribute\([^)]*\)\s+)?var (\w+): (\w+)\??(?: =.*)?$", body, re.M):
        if kind == "Data":
            found += [(f"CD_{name}", "BYTES"), (f"CD_{name}_ckAsset", "ASSET")]
        else:
            found.append((f"CD_{name}", TYPES[kind]))
    return sorted(found)


def record(name: str, rows, grants) -> str:
    width = max(len(field) for field, _ in rows)
    lines = [f"        {field.ljust(width)} {kind}," for field, kind in rows]
    return f"    RECORD TYPE {name} (\n" + "\n".join(lines) + "\n" + ",\n".join(f"        {grant}" for grant in grants) + "\n    );\n"


# The sample types of the Binisoft template. They were deployed to Production before Hera had its own models, and
# CloudKit never lets a deployed record type go: an import without them is refused. Hera doesn't use them.
LEFTOVER = {
    "CD_Folder": {"createdAt": "Date", "deletedAt": "Date", "modifiedAt": "Date", "name": "String", "sortOrder": "Double", "uuid": "UUID"},
    "CD_Item": {"completedAt": "Date", "createdAt": "Date", "deletedAt": "Date", "folder": "String", "importKey": "String", "isDone": "Bool",
                "modifiedAt": "Date", "notes": "String", "sortOrder": "Double", "title": "String", "uuid": "UUID"},
}


def build() -> str:
    source = MODELS.read_text()
    parts = [HEADER, "DEFINE SCHEMA\n"]
    types = {f"CD_{name}": fields(body)
             for name, body in re.findall(r"@Model\nfinal class (\w+): SoftDeletable \{\n(.*?)\n\s+init\(", source, re.S)}
    for name, leftover in LEFTOVER.items():
        types[name] = sorted([("CD_entityName", "STRING")] + [(f"CD_{field}", TYPES[kind]) for field, kind in leftover.items()])
    for name, rows in sorted(types.items()):
        parts.append(record(name, SYSTEM + [('"___recordID"', "REFERENCE QUERYABLE")] + rows,
                            ['GRANT WRITE TO "_creator"', 'GRANT CREATE TO "_icloud"', 'GRANT READ TO "_world"']))
    parts.append(record("Users", SYSTEM + [('"___recordID"', "REFERENCE"), ("roles", "LIST<INT64>")],
                        ['GRANT WRITE TO "_creator"', 'GRANT READ TO "_world"']))
    return "\n".join(parts)


if "--check" in sys.argv:
    if SCHEMA.read_text() != build():
        sys.exit("cloudkit/schema.ckdb is not in step with SyncedModels.swift: run scripts/hera/schema.py")
else:
    SCHEMA.write_text(build())
