#!/usr/bin/env bash
# Pictures of every screen for a review, also further down the page. Hera only; the short set for every
# "[screenshots]" commit is scripts/ci/screenshots.sh. Runs after scripts/ci/build.sh. Output: ci-logs/shots.
# "home:4" = the top and three pages further down (light), and the top in dark.
#   usage: scripts/hera/pictures.sh [phone] [extra] [watch] [mac] [alone]
# "extra" is the iPhone with very large text and without Hera. "alone" shows somebody who has none of our other apps. It only
# comes when it is asked for, because the rest already takes about an hour.
set -uo pipefail
cd "$(dirname "$0")/../.."
. scripts/ci/config.sh
shots="$LOG_DIR/shots"
mkdir -p "$shots"
parts=${*:-phone extra watch mac}

PHONE=${PHONE:-"home:6 journal:4 fitness:6 biology:4 healthscore:4 soulscore:3 healthpart/fitness:3 healthpart/wellbeing:2 healthpart/calm:2 healthpart/nutrition:2 strain:5 recovery:5 sleep:6 stress:4 energy:4 nutrition:4 metric/hrv:4 metric/weight:3 metric/steps:3
  metric/vo2Max:3 metric/restingHeartRate:3 metric/systolic:3 metric/sleepBank:3 metric/wakeTime:2 contributor/vo2max:2 smoking:3 biology/share:1 guide/bloodtest:3 bioage:4 bioage/waiting:1 bioage/birthday:1 bioage/older:1 bioage/even:1 confidence:3 metrics:4 biomarkers:4 biomarker/ldl:4 labreport:3 programs:4 program:4 newprogram:3 workouts:2 workout:3 insights:4 apps:2 guide:3 charts:4
  create:1 session:1 session/training:1 goal:1 experiment:1 experiment/new:1 factor:1 factor/alcohol:1 journalsetup:1 buddy:1 buddy/why:1 buddy/chats:1 buddy/old:1 import:2 import/training:1 questionnaire:1 welcome:1 welcome/profile:1 checkin:1
  people:2 person:3 person/Mia:2 invite:1 invite/file:1 accept:1 confirm:1 sharechoice:2 consent:1 work/reading:1 work/history-open:1 work/lock-open:1 work/failed-open:1 work/news-open:1
  profile:2 sleepnote:1 daypicker:1 arrange:1 measurement:1 measurement/weight:1 labscan:1 labscan/review:2 settings:1 settings/buddy:1 settings/claude:1 settings/voice:1 settings/health:1 settings/person:1
  settings/sleep:1 settings/link:1 settings/export:1 settings/erase:1 settings/reminders:1 settings/devices:1 settings/places:1 settings/trash:1 testnote:1 testnotes:1 testnotes/offer:1 testnotes/button:1 widgets:4 widgets/older:2 widgets/empty:2 tour:1 tour/journal:1 tour/presence:1 tour/health:1 tour/graph:1 tour/chats:1 tour/circle:1 tour/watch-night:1"}
# The same pages with very large text, and without Hera ("Quiet").
LARGE=${LARGE:-"home recovery healthscore biology bioage journal program charts sleepnote profile settings welcome buddy buddy/chats people"}
QUIET=${QUIET:-"home recovery biology journal buddy settings welcome import"}
# What has to work with Apple Health, the journal and Hera herself.
ALONE=${ALONE:-"home:6 healthscore:4 soulscore:3 sleep:6 nutrition:4 fitness:6 recovery:5 settings:1 people:2 welcome:1"}
WATCH=${WATCH:-"scores about energy health night journal plan faces breathe breathed older older:energy empty"}
MAC=${MAC:-"home journal fitness biology sleep healthscore bioage programs charts testnotes settings buddy buddy/old tour"}
MAC_DARK=${MAC_DARK:-"home recovery biology bioage settings buddy tour"}

arguments() {
  case "$1" in
    tour) echo "-Demo -Tour" ;;
    tour/*) echo "-Demo -TourStep ${1#tour/}" ;;
    *) echo "-Demo -DemoScreen ${1/\//:}" ;;
  esac
}

device() { # <"iPhone" or "Apple Watch"> <iOS or watchOS> <preferred word>
  xcrun simctl list devices available -j | python3 -c "
import json, sys
kind, system, best = sys.argv[1:]
devices = json.load(sys.stdin)['devices']
found = [d for runtime, items in devices.items() if system in runtime for d in items if d['name'].startswith(kind)]
found.sort(key=lambda d: (best not in d['name'], 'Max' in d['name'] or 'Ultra' in d['name']))
print(found[0]['udid'] if found else '')" "$1" "$2" "$3"
}

# True while the iPhone shows only the empty launch screen (one colour below the status bar).
is_blank() {
  xcrun simctl io "$id" screenshot --type=png "$LOG_DIR/pace.png" > /dev/null 2>&1 || return 0
  sips -z 64 32 -s format bmp "$LOG_DIR/pace.png" --out "$LOG_DIR/pace.bmp" > /dev/null 2>&1
  python3 -c "
import sys
data = open(sys.argv[1], 'rb').read()
start, step = int.from_bytes(data[10:14], 'little'), int.from_bytes(data[28:30], 'little') // 8
rows = data[start:start + 32 * 54 * step] if int.from_bytes(data[22:26], 'little', signed=True) > 0 else data[start + 32 * 10 * step:]
sys.exit(0 if all(max(rows[c::step]) - min(rows[c::step]) < 40 for c in range(3)) else 1)" "$LOG_DIR/pace.bmp"
}

# Some Macs need 15 seconds for a start that takes others two. Every picture then waits longer, or it shows nothing.
measure_pace() { # <more arguments…>
  local begin=$SECONDS
  xcrun simctl terminate "$id" "$bundle" 2>/dev/null
  xcrun simctl launch "$id" "$bundle" -Demo "$@" > /dev/null
  while is_blank && [ $((SECONDS - begin)) -lt 60 ]; do sleep 1; done
  local seconds=$((SECONDS - begin))
  slower=0; [ "$seconds" -gt 5 ] && slower=$((seconds * 3 / 2))
  rm -f "$LOG_DIR/pace.png" "$LOG_DIR/pace.bmp"
  echo "first picture after $seconds s, every picture waits $slower s longer"
}

shoot() { # <file> <seconds> <arguments…>, on the iPhone that start_phone has started
  local file=$1 wait=$(($2 + ${slower:-0})); shift 2
  xcrun simctl terminate "$id" "$bundle" 2>/dev/null
  xcrun simctl launch "$id" "$bundle" "$@" > /dev/null
  sleep "$wait"
  xcrun simctl io "$id" screenshot "$shots/$file.png" > /dev/null 2>&1
}

start_phone() { # <more arguments…>, the same that every picture gets
  local app="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/$IOS_PRODUCT.app"
  [ -d "$app" ] || { echo "no iOS build"; return 1; }
  bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
  id=$(device iPhone iOS Pro)
  xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" -b
  xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  xcrun simctl install "$id" "$app"
  # The first start works out the demo person; every later one reads the result. The patterns come last, and a start
  # that is stopped before they are found leaves every later picture with "no patterns yet".
  local demo waited
  demo="$(xcrun simctl get_app_container "$id" "$bundle" data)/tmp/hera-demo.json"
  # What another part left there would look finished, but can belong to somebody with other apps.
  rm -f "$demo"
  xcrun simctl launch "$id" "$bundle" -Demo "$@" > /dev/null; sleep 45
  for ((waited = 0; waited < 40; waited++)); do
    grep -q '"insights":{' "$demo" 2>/dev/null && break
    sleep 5
  done
  measure_pace "$@"
}

phone() {
  local id bundle
  start_phone || return
  local entry name pages file page
  for appearance in light dark; do
    xcrun simctl ui "$id" appearance $appearance
    for entry in $PHONE; do
      name=${entry%:*}; pages=${entry##*:}; file=$(echo "$name" | tr '/' '-')
      # shellcheck disable=SC2046
      shoot "iphone-$file-$appearance" 9 $(arguments "$name")
      [ $appearance = light ] || continue
      for ((page = 1; page < pages; page++)); do
        # shellcheck disable=SC2046
        shoot "iphone-$file-light-$((page + 1))" 10 $(arguments "$name") -DemoScroll $page
      done
    done
  done
  xcrun simctl spawn "$id" log show --last 5m --predicate "process == \"$IOS_PRODUCT\"" --style compact > "$shots/iphone-log.txt" 2>&1
  xcrun simctl shutdown "$id"
}

extra() {
  local id bundle name
  start_phone || return
  xcrun simctl ui "$id" appearance light
  for name in $QUIET; do
    # shellcheck disable=SC2046
    shoot "iphone-$(echo "$name" | tr '/' '-')-quiet" 9 $(arguments "$name") -DemoPresence quiet
  done
  xcrun simctl ui "$id" content_size accessibility-large
  for name in $LARGE; do
    # shellcheck disable=SC2046
    shoot "iphone-$(echo "$name" | tr '/' '-')-large" 9 $(arguments "$name")
  done
  xcrun simctl ui "$id" content_size large
  xcrun simctl shutdown "$id"
}

alone() {
  local id bundle entry name pages file page
  start_phone -DemoAlone YES || return
  xcrun simctl ui "$id" appearance light
  for entry in $ALONE; do
    name=${entry%:*}; pages=${entry##*:}; file=$(echo "$name" | tr '/' '-')
    # shellcheck disable=SC2046
    shoot "iphone-$file-alone" 9 $(arguments "$name") -DemoAlone YES
    for ((page = 1; page < pages; page++)); do
      # shellcheck disable=SC2046
      shoot "iphone-$file-alone-$((page + 1))" 10 $(arguments "$name") -DemoAlone YES -DemoScroll $page
    done
  done
  xcrun simctl shutdown "$id"
}

watch() {
  local app="$DERIVED_DATA/Build/Products/Debug-watchsimulator/$WATCH_SCHEME.app" id bundle screen
  [ -d "$app" ] || { echo "no watch build"; return; }
  bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
  id=$(device "Apple Watch" watchOS Series)
  [ -n "$id" ] || { echo "no watch simulator"; return; }
  xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" "$app"
  for screen in $WATCH; do
    xcrun simctl terminate "$id" "$bundle" 2>/dev/null
    xcrun simctl launch "$id" "$bundle" -Demo -DemoScreen "$screen" > /dev/null
    sleep 10
    xcrun simctl io "$id" screenshot "$shots/watch-$(echo "$screen" | tr ':' '-').png" > /dev/null 2>&1
  done
  xcrun simctl shutdown "$id"
}

mac() {
  local app="$DERIVED_DATA/Build/Products/Debug/$MAC_PRODUCT.app" screen
  [ -d "$app" ] || { echo "no macOS build"; return; }
  open "$app" --args -Demo; sleep 40
  for screen in $MAC; do
    pkill -x "$MAC_PRODUCT"; sleep 1
    # shellcheck disable=SC2046
    open "$app" --args $(arguments "$screen"); sleep 5
    open "$app"; sleep 4
    screencapture -x "$shots/mac-$(echo "$screen" | tr '/' '-').png"
  done
  for screen in $MAC_DARK; do
    pkill -x "$MAC_PRODUCT"; sleep 1
    # shellcheck disable=SC2046
    open "$app" --args $(arguments "$screen") -DemoAppearance dark; sleep 5
    open "$app"; sleep 4
    screencapture -x "$shots/mac-$(echo "$screen" | tr '/' '-')-dark.png"
  done
  pkill -x "$MAC_PRODUCT"
}

for part in $parts; do "$part"; done
# About 200 pictures: half the size is still easy to read and keeps the results branch small.
find "$shots" -name "iphone-*.png" -exec sips -Z 1400 {} \; > /dev/null 2>&1
find "$shots" -name "mac-*.png" -exec sips -Z 1800 {} \; > /dev/null 2>&1
ls "$shots" | wc -l
