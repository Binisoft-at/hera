#!/usr/bin/env bash
# Only in a scratch branch: uses the test notes like a person would.
set -uo pipefail
cd "$(dirname "$0")/.."; . scripts/ci/config.sh
shots="$LOG_DIR/shots"; work=$(mktemp -d); mkdir -p "$shots"
id=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=[x for r,i in json.load(sys.stdin)['devices'].items() if 'iOS-26' in r for x in i if x['name'].startswith('iPhone')]
d.sort(key=lambda x:('Pro' not in x['name'],'Max' in x['name'])); print(d[0]['udid'])")
xcrun simctl shutdown all; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b
xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
common=(-project "$PROJECT" -derivedDataPath "$DERIVED_DATA" CODE_SIGNING_ALLOWED=NO -skipPackagePluginValidation -parallel-testing-enabled NO)
try() { # <name> <arguments…>
  local name=$1; shift
  xcodebuild test "${common[@]}" "$@" -resultBundlePath "$work/$name.xcresult" > "$LOG_DIR/$name.log" 2>&1
  grep -E "Test Case.*(passed|failed)|error:|\*\* TEST" "$LOG_DIR/$name.log" | sort -u | head -80 | tee "$shots/$name.txt"
  xcrun xcresulttool export attachments --path "$work/$name.xcresult" --output-path "$work/$name-files"
  python3 - "$work/$name-files" "$shots" <<'PY'
import json,shutil,sys,os
folder,out=sys.argv[1:]
for test in json.load(open(folder+"/manifest.json")):
    for a in test["attachments"]:
        n=a.get("suggestedHumanReadableName","")
        if n.startswith("ui-"): shutil.copy(os.path.join(folder,a["exportedFileName"]), os.path.join(out,n.split("_")[0]+os.path.splitext(a["exportedFileName"])[1]))
PY
}
try notes-ios -scheme NotesUI -destination "id=$id"
data=$(xcrun simctl get_app_container "$id" at.binisoft.hera data)
find "$data" -path "*TestNotes*" | sed "s#$data##" | sort > "$shots/notes-files.txt"
zip=$(find "$data/tmp" -name "*.zip" | head -1)
if [ -n "$zip" ]; then
  unzip -l "$zip" > "$shots/notes-zip.txt"; mkdir -p "$work/zip"; unzip -oq "$zip" -d "$work/zip"
  cp "$work"/zip/*/*.md "$shots/notes-text.txt"; cp "$work"/zip/*/*page.jpg "$shots/"; head -40 "$work"/zip/*/Protokoll.txt > "$shots/notes-log.txt"
fi
[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 26 ] || try notes-mac -scheme NotesUIMac -destination "platform=macOS"
# Why Hera ended, if she did.
sleep 20
find ~/Library/Logs/DiagnosticReports "$HOME/Library/Logs/CoreSimulator/$id" -name "Hera*" 2>/dev/null | while read -r file; do head -c 400000 "$file" > "$shots/crash-$(basename "$file").txt"; done
xcrun simctl spawn "$id" log show --last 60m --style compact --predicate 'process == "Hera" AND (messageType == fault OR messageType == error OR eventMessage CONTAINS "Terminating app" OR eventMessage CONTAINS "Fatal")' 2>/dev/null | cut -c1-600 | grep -vE "CFNetwork|nw_|Metal" | tail -400 > "$shots/notes-faults.txt"
xcrun simctl spawn "$id" log show --last 60m --style compact --predicate 'eventMessage CONTAINS "at.binisoft.hera" AND (eventMessage CONTAINS "exited" OR eventMessage CONTAINS "crash" OR eventMessage CONTAINS "termination" OR eventMessage CONTAINS "killed")' 2>/dev/null | cut -c1-600 | tail -60 > "$shots/notes-ends.txt"
find "$shots" -name "ui-*.png" -exec sips -Z 1400 {} \; > /dev/null 2>&1
ls "$shots"
