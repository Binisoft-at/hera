#!/usr/bin/env bash
# Scratch only: pictures for the website, full size, in the made-up afternoon of the demo person.
#   usage: scripts/hera/reference.sh [phone-de] [phone-en] [pad] [watch] [mac]
set -uo pipefail
cd "$(dirname "$0")/../.."
lib=$(mktemp); sed '/^for part in/,$d' scripts/hera/pictures.sh | sed 's#^cd .*##; s#^parts=.*##' > "$lib"; . "$lib"

# A time zone in which it is five in the afternoon now, so rings and curves are well filled.
offset=$((17 - 10#$(date -u +%H))); [ $offset -gt 12 ] && offset=$((offset - 24)); [ $offset -lt -12 ] && offset=$((offset + 24))
if [ $offset -ge 0 ]; then zone="Etc/GMT-$offset"; else zone="Etc/GMT+$((-offset))"; fi
sudo systemsetup -settimezone "$zone" 2>&1 | tail -1; sudo ln -sf "/var/db/timezone/zoneinfo/$zone" /etc/localtime
export TZ="$zone" SIMCTL_CHILD_TZ="$zone"
echo "zone $zone, now $(date)"

language=german
quiet() { echo "-hera.testNotes.button NO -hera.language $language"; }

snap() { # <file> <arguments…>
  local file=$1; shift
  xcrun simctl terminate "$id" "$bundle" 2>/dev/null
  xcrun simctl status_bar "$id" override --time "$(date +%H:%M)" 2>/dev/null
  # shellcheck disable=SC2046
  xcrun simctl launch "$id" "$bundle" "$@" $(quiet) > /dev/null
  sleep $((10 + ${slower:-0}))
  xcrun simctl io "$id" screenshot "$shots/$file.png" > /dev/null 2>&1
}

begin() { # <kind> <preferred word> <de_AT or en_GB>
  local app="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/$IOS_PRODUCT.app" demo waited
  [ -d "$app" ] || { echo "no iOS build"; return 1; }
  bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
  id=$(device "$1" iOS "$2"); [ -n "$id" ] || { echo "no $1"; return 1; }
  xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" -b > /dev/null
  xcrun simctl spawn "$id" defaults write .GlobalPreferences AppleLocale "$3"
  xcrun simctl spawn "$id" defaults write .GlobalPreferences AppleLanguages -array "${3%_*}"
  xcrun simctl shutdown "$id"; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null
  xcrun simctl list devices booted
  xcrun simctl status_bar "$id" override --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 --operatorName ""
  xcrun simctl install "$id" "$app"
  demo="$(xcrun simctl get_app_container "$id" "$bundle" data)/tmp/hera-demo.json"; rm -f "$demo"
  # shellcheck disable=SC2046
  xcrun simctl launch "$id" "$bundle" -Demo $(quiet) > /dev/null; sleep 45
  for ((waited = 0; waited < 40; waited++)); do grep -q '"insights":{' "$demo" 2>/dev/null && break; sleep 5; done
  # shellcheck disable=SC2046
  measure_pace $(quiet)
}

walk() { # <prefix> <light list> <dark list>
  local prefix=$1 entry name pages file page
  xcrun simctl ui "$id" appearance light
  for entry in $2; do
    name=${entry%:*}; pages=${entry##*:}; file=$(echo "$name" | tr '/' '-')
    for ((page = 0; page < pages; page++)); do
      # shellcheck disable=SC2046
      if [ $page = 0 ]; then snap "$prefix-light-$file" $(arguments "$name"); else snap "$prefix-light-$file-$((page + 1))" $(arguments "$name") -DemoScroll $page; fi
    done
  done
  xcrun simctl ui "$id" appearance dark
  for name in $3; do
    # shellcheck disable=SC2046
    snap "$prefix-dark-$(echo "$name" | tr '/' '-')" $(arguments "$name")
  done
  xcrun simctl shutdown "$id"
}

phone-de() {
  local id bundle slower; language=german
  begin iPhone Pro de_AT || return
  walk iphone-de "home:4 strain:2 recovery:3 sleep:3 stress:2 energy:2 journal:2 fitness:3 biology:2 bioage:2 healthscore:2 nutrition:2 metric/hrv:1 biomarkers:1 biomarker/ldl:1 programs:1 program:1 insights:1 buddy:1 buddy/why:1 buddy/chats:1 create:1 import:1 people:1 widgets:2 sleepnote:1 welcome:1 tour:1 charts:1" \
    "home strain recovery sleep stress energy journal fitness biology bioage healthscore nutrition buddy buddy/why biomarkers program widgets insights"
}

phone-dark() {
  local id bundle slower; language=german
  begin iPhone Pro de_AT || return
  walk iphone-de "" "home strain recovery sleep stress energy journal fitness biology bioage healthscore nutrition buddy buddy/why biomarkers program widgets insights"
}

phone-en() {
  local id bundle slower; language=english
  begin iPhone Pro en_GB || return
  walk iphone-en "home:3 strain:1 recovery:2 sleep:3 stress:1 energy:1 journal:1 fitness:2 biology:1 bioage:1 healthscore:1 nutrition:1 biomarkers:1 program:1 insights:1 buddy:1 widgets:1 welcome:1" \
    "home strain recovery sleep energy fitness biology bioage healthscore buddy"
}

pad() {
  local id bundle slower; language=german
  begin iPad Pro de_AT || return
  walk ipad-de "home:1 sleep:1 recovery:1 fitness:1 biology:1" "home sleep"
}

watch() {
  local app="$DERIVED_DATA/Build/Products/Debug-watchsimulator/$WATCH_SCHEME.app" id bundle screen word locale
  [ -d "$app" ] || { echo "no watch build"; return; }
  bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
  id=$(device "Apple Watch" watchOS Series); [ -n "$id" ] || { echo "no watch"; return; }
  xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" -b > /dev/null
  for word in de en; do
    [ $word = de ] && { locale=de_AT; language=german; } || { locale=en_GB; language=english; }
    xcrun simctl spawn "$id" defaults write .GlobalPreferences AppleLocale $locale
    xcrun simctl spawn "$id" defaults write .GlobalPreferences AppleLanguages -array $word
    xcrun simctl shutdown "$id"; xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b > /dev/null
    xcrun simctl install "$id" "$app"
    for screen in scores energy health plan journal faces breathe; do
      xcrun simctl terminate "$id" "$bundle" 2>/dev/null
      xcrun simctl launch "$id" "$bundle" -Demo -DemoScreen "$screen" -hera.language $language > /dev/null
      sleep 11
      xcrun simctl io "$id" screenshot "$shots/watch-$word-$screen.png" > /dev/null 2>&1
    done
  done
  xcrun simctl shutdown "$id"
}

mac() {
  local app="$DERIVED_DATA/Build/Products/Debug/$MAC_PRODUCT.app" tools shot screen look word
  [ -d "$app" ] || { echo "no macOS build"; return; }
  tools=$(mktemp -d)
  cat > "$tools/mode.swift" <<'SWIFT'
import CoreGraphics
let screen = CGMainDisplayID()
let all = CGDisplayCopyAllDisplayModes(screen, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as! [CGDisplayMode]
for m in all { print("mode", m.width, m.height, m.pixelWidth, m.pixelHeight) }
let sharp = all.filter { $0.pixelWidth == 2 * $0.width && $0.width >= 1200 && $0.width <= 2000 }.max { $0.width * $0.height < $1.width * $1.height }
let big = all.filter { $0.width <= 2560 }.max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
if let mode = sharp ?? big {
    var change: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&change)
    CGConfigureDisplayWithDisplayMode(change, screen, mode, nil)
    print("set", mode.width, mode.height, mode.pixelWidth, CGCompleteDisplayConfiguration(change, .permanently).rawValue)
}
SWIFT
  cat > "$tools/window.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]]
let mine = list.filter { $0["kCGWindowOwnerName"] as? String == CommandLine.arguments[1] && $0["kCGWindowLayer"] as? Int == 0 }
func area(_ w: [String: Any]) -> Double { let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]; return (b["Width"] ?? 0) * (b["Height"] ?? 0) }
if let w = mine.max(by: { area($0) < area($1) }) { print(w["kCGWindowNumber"] as! Int) }
SWIFT
  cat > "$tools/sharp.m" <<'OBJC'
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI;
@property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end
int main(void) { @autoreleasepool {
  CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  d.queue = dispatch_get_main_queue(); d.name = @"Sharp"; d.maxPixelsWide = 3200; d.maxPixelsHigh = 2000;
  d.sizeInMillimeters = CGSizeMake(344, 215); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
  CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new]; s.hiDPI = 1;
  s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1600 height:1000 refreshRate:60]];
  BOOL ok = v && [v applySettings:s]; printf("virtual %d id %u\n", ok, v.displayID); fflush(stdout);
  if (!ok) return 1;
  sleep(3);
  CGDirectDisplayID all[8]; uint32_t n = 0; CGGetActiveDisplayList(8, all, &n);
  CGDisplayConfigRef c; CGBeginDisplayConfiguration(&c); CGConfigureDisplayOrigin(c, v.displayID, 0, 0);
  int x = 1600; for (uint32_t i = 0; i < n; i++) if (all[i] != v.displayID) { CGConfigureDisplayOrigin(c, all[i], x, 0); x += (int)CGDisplayPixelsWide(all[i]); }
  printf("arranged %d\n", CGCompleteDisplayConfiguration(c, kCGConfigureForSession)); fflush(stdout);
  dispatch_main();
} }
OBJC
  clang -fobjc-arc -framework Foundation -framework CoreGraphics -o "$tools/sharp" "$tools/sharp.m" && { "$tools/sharp" & sharp=$!; }
  sleep 10
  swift "$tools/mode.swift"; sleep 4
  swiftc -o "$tools/window" "$tools/window.swift"
  open --env TZ="$TZ" "$app" --args -Demo; sleep 40
  shot() { # <file> <arguments…>
    local file=$1 window; shift
    pkill -x "$MAC_PRODUCT"; sleep 1
    open --env TZ="$TZ" "$app" --args "$@"; sleep 6
    open "$app"; sleep 5
    window=$("$tools/window" "$MAC_PRODUCT")
    if [ -n "$window" ]; then screencapture -x -o -l "$window" "$shots/$file.png"; else echo "no window for $file"; fi
  }
  for word in de en; do
    [ $word = de ] && language=german || language=english
    shot warm $(arguments home) -hera.language $language; sleep 40; rm -f "$shots/warm.png"
    for screen in home strain sleep recovery healthscore bioage biology fitness programs journal; do
      # shellcheck disable=SC2046
      shot "mac-$word-light-$screen" $(arguments "$screen") -hera.language $language
    done
    for screen in home strain sleep recovery healthscore biology; do
      # shellcheck disable=SC2046
      shot "mac-$word-dark-$screen" $(arguments "$screen") -DemoAppearance dark -hera.language $language
    done
  done
  screencapture -x "$shots/mac-whole.png"
  pkill -x "$MAC_PRODUCT"; [ -n "${sharp:-}" ] && kill "$sharp"; true
}

for part in "$@"; do echo "=== $part $(date)"; "$part"; done 2>&1 | tee "$LOG_DIR/reference.log"
ls -la "$shots"
