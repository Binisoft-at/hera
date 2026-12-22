#!/usr/bin/env python3
"""Lists every SF Symbol name used in the code, one per line. scripts/hera/check-symbols.sh looks each one up on a Mac."""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
FOLDERS = ["App/Sources", "Shared", "Watch", "Widgets", "WatchWidgets", "Packages/HeraCore/Sources"]
NAME = re.compile(r'"([a-z][a-z0-9]*(?:\.[a-z0-9]+)*)"')
DIRECT = re.compile(r'(?:systemImage|systemName|symbol|icon)\w*\s*[:=(]\s*[^"\n]*?((?:"[^"\n]*"[^"\n]*?)+)', re.I)
BLOCK = re.compile(r'(?:var|func|let)\s+\w*(?:symbol|icon)\w*[^\n{]*\{', re.I)


def blocks(text):
    for match in BLOCK.finditer(text):
        depth, end = 1, match.end()
        while depth and end < len(text):
            depth += {"{": 1, "}": -1}.get(text[end], 0)
            end += 1
        yield text[match.end():end]


names = {}
for folder in FOLDERS:
    for path in sorted((ROOT / folder).rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        for line in text.splitlines():
            if line.lstrip().startswith("//"):
                continue
            if re.search(r"systemImage|systemName|symbol|icon", line, re.I):
                for name in re.findall(r'(?:systemImage|systemName|\w*symbol|\w*icon)\s*[:(=]\s*(?:[^",\n]*\?\s*)?"([a-z0-9.]+)"(?:\s*:\s*"([a-z0-9.]+)")?', line, re.I):
                    for part in name:
                        if part:
                            names.setdefault(part, path.name)
        for block in blocks(text):
            for name in NAME.findall(block):
                names.setdefault(name, path.name)
for name in sorted(names):
    print(f"{name}\t{names[name]}")
