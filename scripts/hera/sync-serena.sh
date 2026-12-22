#!/usr/bin/env bash
# Copies Serena's sleep engine into Hera, so both apps always show the same sleep score. The one difference is
# serena-compile.patch: a formula in steps, because a slow Mac can't type-check it in one line. The result is the same.
# Usage: scripts/hera/sync-serena.sh /path/to/serena [commit]   (never edit Packages/SerenaCore by hand)
#
# Only what Hera needs comes along: the files HeraSleep uses, what those need to compile, and their tests. Serena's alarms,
# sounds, CSV, programs and tour stay with her. When the engine needs another file, the compiler names it: add it here.
set -euo pipefail
src="${1:?path to a serena checkout}"
commit="$(git -C "$src" rev-parse --verify "${2:-HEAD}^{commit}")"
root="$(cd "$(dirname "$0")/../.." && pwd)"

sources=(
  # Nights, score, need, debt and bedtime.
  SleepData NightBuilder NightMetrics NightLog NightFlow DayClock SleepScore SleepNeed SleepDebt SleepTrends Regularity
  Chronotype BedtimeAdvisor DayAnalysis NightVitalsBuilder HealthRecords SerenaSettings SerenaFormat Baselines
  # Needed by those.
  BuddyMessage DayFactors EnergyForecast ExchangeFormat InsightPatterns Insights NightRatings NightStory
  # The file Serena writes for Hera.
  HeraSleepFormat HeraFeed HeraWriter
  # Needed by the tests, the ones here and Hera's own.
  DemoSleep Habits
)
tests=(DayAnalysisTests HeraTests NightBuilderTests RhythmTests ScoreTimingTests ScoringTests SourceSelectionTests)

files=(Packages/SerenaCore/Package.swift Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera)
for name in "${sources[@]}"; do files+=("Packages/SerenaCore/Sources/SerenaCore/$name.swift"); done
for name in "${tests[@]}"; do files+=("Packages/SerenaCore/Tests/SerenaCoreTests/$name.swift"); done

# A missing file must stop everything before the old copy is gone.
new="$(mktemp -d)"
trap 'rm -rf "$new"' EXIT
git -C "$src" archive "$commit" "${files[@]}" | tar -x -C "$new"
echo "$commit" > "$new/Packages/SerenaCore/SOURCE_COMMIT"
# When this fails, that formula has changed: make the patch anew, or delete it if Serena has the steps herself by now.
(cd "$new" && patch -p1 --no-backup-if-mismatch < "$root/scripts/hera/serena-compile.patch")
rm -rf "$root/Packages/SerenaCore"
mv "$new/Packages/SerenaCore" "$root/Packages/SerenaCore"
echo "SerenaCore copied from $commit"
