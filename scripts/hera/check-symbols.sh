#!/usr/bin/env bash
# Looks up every SF Symbol the code names on this Mac. A wrong name is only an empty spot in the app, no compiler sees it.
# Unknown names end up in ci-logs/symbols.errors.txt and make the script fail.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p ci-logs
work=$(mktemp -d)
python3 scripts/hera/symbols.py > "$work/names.tsv"
cat > "$work/main.swift" <<'SWIFT'
import AppKit
var unknown = 0
while let line = readLine() {
    let parts = line.split(separator: "\t").map(String.init)
    guard let name = parts.first, NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil else { continue }
    print("\(parts.last ?? "?"): error: there is no SF Symbol \"\(name)\"")
    unknown += 1
}
exit(unknown == 0 ? 0 : 1)
SWIFT
swiftc -o "$work/check" "$work/main.swift"
if "$work/check" < "$work/names.tsv" > "$work/unknown.txt"; then
  echo "$(wc -l < "$work/names.tsv") symbols, all known"
else
  cat "$work/unknown.txt"
  cp "$work/unknown.txt" ci-logs/symbols.errors.txt
  exit 1
fi
