#!/usr/bin/env bash
# Copies Serena's sleep engine into Hera unchanged, so both apps always show the same sleep score.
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
  Chronotype BedtimeAdvisor DayAnalysis NightVitalsBuilder SerenaSettings SerenaFormat Baselines
  # Needed by those.
  BuddyMessage DayFactors EnergyForecast ExchangeFormat InsightPatterns Insights NightRatings NightStory
  # The file Serena writes for Hera.
  HeraSleepFormat HeraFeed HeraWriter
  # Needed by the tests, the ones here and Hera's own.
  DemoSleep Habits
)
# This one stays as it was at that commit. Since then it also describes what Serena sends to her watch and needs her questions, reports and
# messages for that. How a night is read and rated doesn't depend on it.
earlier="Packages/SerenaCore/Sources/SerenaCore/HealthRecords.swift" earlierCommit=81fce50e65ce244bd7fd392fc06c42db0466eb6c
# ScoreMeasuredTests needs her trends and her coach. What it says about the score is in SleepRulesTests of HeraCore.
tests=(DayAnalysisTests HeraReaderTests HeraTests NightBuilderTests RhythmTests ScoreTimingTests ScoringTests SourceSelectionTests)

files=(Packages/SerenaCore/Package.swift Packages/SerenaCore/Tests/SerenaCoreTests/Fixtures/hera)
for name in "${sources[@]}"; do files+=("Packages/SerenaCore/Sources/SerenaCore/$name.swift"); done
for name in "${tests[@]}"; do files+=("Packages/SerenaCore/Tests/SerenaCoreTests/$name.swift"); done

# A missing file must stop everything before the old copy is gone.
new="$(mktemp -d)"
trap 'rm -rf "$new"' EXIT
git -C "$src" archive "$commit" "${files[@]}" | tar -x -C "$new"
git -C "$src" archive "$earlierCommit" "$earlier" | tar -x -C "$new"
echo "$commit" > "$new/Packages/SerenaCore/SOURCE_COMMIT"
rm -rf "$root/Packages/SerenaCore"
mv "$new/Packages/SerenaCore" "$root/Packages/SerenaCore"
echo "SerenaCore copied from $commit"
