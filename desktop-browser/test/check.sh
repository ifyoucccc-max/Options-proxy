#!/bin/bash
# Run on a Mac after building for the simulator:
#   test/check.sh path/to/DesktopBrowser.app
# Opens a phone-friendly test page in the app and checks it got the desktop layout.
set -euo pipefail
app="$1"
here="$(cd "$(dirname "$0")" && pwd)"
log="$(mktemp)"

python3 -m http.server 8765 --bind 127.0.0.1 --directory "$here" >"$log" 2>&1 &
server=$!
trap 'kill $server' EXIT

device=$(xcrun simctl list devices available | grep -m1 -E '^ +iPhone' | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device"
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" com.example.desktopbrowser -startURL http://localhost:8765/index.html

for _ in $(seq 60); do
  grep -q '/report?' "$log" && break
  sleep 2
done
sleep 2
xcrun simctl io "$device" screenshot screenshot.png

report=$(grep -m1 -o '/report?[^ ]*' "$log") || { echo "FAIL: page never reported"; cat "$log"; exit 1; }
echo "$report"
for expected in innerWidth=1280 screenWidth=1280 platform=MacIntel touch=0 phoneCSS=false mobileUA=false; do
  [[ "$report" == *"$expected"* ]] || { echo "FAIL: expected $expected"; exit 1; }
done
echo "PASS: the site served its desktop layout"
