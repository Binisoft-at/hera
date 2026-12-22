#!/usr/bin/env bash
# Copies Serena's sleep engine into Hera, byte for byte, so both apps always show the same sleep score.
# Usage: scripts/hera/sync-serena.sh /path/to/serena   (never edit Packages/SerenaCore by hand)
set -euo pipefail
src="${1:?path to a serena checkout}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
rm -rf "$root/Packages/SerenaCore"
mkdir -p "$root/Packages/SerenaCore"
cp -a "$src/Packages/SerenaCore/Package.swift" "$src/Packages/SerenaCore/Sources" "$src/Packages/SerenaCore/Tests" "$root/Packages/SerenaCore/"
git -C "$src" rev-parse HEAD > "$root/Packages/SerenaCore/SOURCE_COMMIT"
echo "SerenaCore copied from $(cat "$root/Packages/SerenaCore/SOURCE_COMMIT")"
