#!/bin/bash
# Usage: preview-screenshot.sh <device-name> <out.png> [light|dark]
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "usage: $0 <device-name> <out.png> [light|dark]" >&2
    exit 64
fi
device_name=$1 out=$2 appearance=${3:-light}
[[ $appearance == light || $appearance == dark ]] || { echo "appearance must be light or dark" >&2; exit 64; }

root=$(cd "$(dirname "$0")/.." && pwd)
derived_data="${TMPDIR:-/tmp}/notecal-$device_name"

udid=$(xcrun simctl list devices -j | python3 -c '
import json, sys
name = sys.argv[1]
for devices in json.load(sys.stdin)["devices"].values():
    for d in devices:
        if d["name"] == name and d["isAvailable"]:
            print(d["udid"]); sys.exit()
' "$device_name")

if [[ -z $udid ]]; then
    read -r runtime device_type < <(xcrun simctl list runtimes -j | python3 -c '
import json, re, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
runtime = max(runtimes, key=lambda r: [int(p) for p in r["version"].split(".")])
pros = [t for t in runtime["supportedDeviceTypes"] if re.fullmatch(r"iPhone \d+ Pro", t["name"])]
pro = max(pros, key=lambda t: int(t["name"].split()[1]))
print(runtime["identifier"], pro["identifier"])
')
    udid=$(xcrun simctl create "$device_name" "$device_type" "$runtime")
fi

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null

cd "$root"
xcodegen generate --quiet
xcodebuild -project NoteCal.xcodeproj -scheme NoteCal -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived_data" build -quiet

app="$derived_data/Build/Products/Debug-iphonesimulator/NoteCal.app"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")

xcrun simctl install "$udid" "$app"
xcrun simctl ui "$udid" appearance "$appearance"
xcrun simctl terminate "$udid" "$bundle_id" 2>/dev/null || true
xcrun simctl launch "$udid" "$bundle_id" -preview-home >/dev/null
sleep 6
mkdir -p "$(dirname "$out")"
xcrun simctl io "$udid" screenshot "$out" >/dev/null
echo "$out"
