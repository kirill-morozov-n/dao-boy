#!/bin/zsh
# All automated tests that run on the Mac: logic, the watch app and the iPhone app in simulators.
# The tests on the real iPhone (Apple Health, background gong) are separate: scripts/e2e-device.sh
#
# Usage: scripts/e2e.sh [logic] [watch] [ios]      (no arguments = everything available)
set -uo pipefail
cd "$(dirname "$0")/.."
DD=${DERIVED_DATA:-$PWD/build/e2e-dd}
OUT="$PWD/build/e2e"; mkdir -p "$OUT"
WANT=("$@"); [ ${#WANT[@]} -eq 0 ] && WANT=(logic watch ios)
PASS=0; FAIL=0; SKIP=0
report() { # <label> <log>
  local passed failed
  passed=$(grep -c "Test Case.*passed" "$2"); failed=$(grep -c "Test Case.*failed" "$2")
  PASS=$((PASS + passed)); FAIL=$((FAIL + failed))
  grep -E "Test Case.*failed|error: -\[" "$2" | sed 's/^/  /'
  if [ "$passed" -eq 0 ] && [ "$failed" -eq 0 ]; then FAIL=$((FAIL + 1)); echo "FAIL  $1: nothing ran (see $2)"; tail -5 "$2" | sed 's/^/  /'
  else echo "$1: $passed passed, $failed failed"; fi
}
device() { xcrun simctl list devices available | grep -E "$1" | head -1 | grep -oE "[0-9A-F]{8}-[0-9A-F-]{27}"; }

xcodegen generate >/dev/null

if (( ${WANT[(I)logic]} )); then
  (cd Packages/RingsCore && swift test) > "$OUT/logic.log" 2>&1
  n=$(grep -oE "Executed [0-9]+ tests, with [0-9]+ failures" "$OUT/logic.log" | tail -1)
  p=$(echo "$n" | awk '{print $2}'); f=$(echo "$n" | awk '{print $5}')
  PASS=$((PASS + ${p:-0} - ${f:-0})); FAIL=$((FAIL + ${f:-1}))
  echo "logic: ${n:-did not run}"
fi

if (( ${WANT[(I)watch]} )); then
  W=$(device "Apple Watch Ultra 2")
  xcodebuild test -project Tracker.xcodeproj -scheme TrackerWatch -destination "platform=watchOS Simulator,id=$W" \
    -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO > "$OUT/watch.log" 2>&1
  report "watch UI" "$OUT/watch.log"
fi

if (( ${WANT[(I)ios]} )); then
  P=$(device "iPhone 15 Pro \(")
  if [ -z "$P" ]; then
    SKIP=$((SKIP + 1)); echo "SKIP  iPhone UI: no iOS simulator installed (xcodebuild -downloadPlatform iOS)"
  else
    xcodebuild test -project Tracker.xcodeproj -scheme Tracker -destination "platform=iOS Simulator,id=$P" \
      -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO > "$OUT/ios.log" 2>&1
    report "iPhone UI" "$OUT/ios.log"
  fi
fi

echo "================ E2E: $PASS passed, $FAIL failed, $SKIP skipped ================"
[ $FAIL -eq 0 ] && [ $SKIP -eq 0 ]
