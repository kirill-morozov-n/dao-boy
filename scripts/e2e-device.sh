#!/bin/zsh
# End-to-end tests of «Дао-Бой» on the connected iPhone.
#
# Xcode 15.2 cannot attach to iOS 27, so the scenarios are built into the Debug app (iOS/E2E/E2ERunner.swift).
# This script installs the build, puts the run configuration into the app's Documents over USB (AFC) and waits
# for the report. You open the app on the phone twice when asked. The tests use their own copy of the strength
# log; what they write to Apple Health they delete again.
#
# Usage: scripts/e2e-device.sh [--no-install] [--shots]     (build/ must hold the signed Debug build)
#   --shots: one launch that only walks the screens and saves screenshots
set -uo pipefail
cd "$(dirname "$0")/.."
BUNDLE=com.kmorozov.rings
APP="$PWD/build/Debug-iphoneos/Tracker.app"
OUT="$PWD/build/e2e-device"
rm -rf "$OUT"; mkdir -p "$OUT"
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "PASS  $1"; }
ko() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; }
afc() { { printf '%s\n' "$@"; echo exit; } | afcclient --container $BUNDLE 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
XFER=$(mktemp -d /tmp/rings-e2e.XXXXXX)
trap 'rm -rf "$XFER"' EXIT

idevice_id -l | grep -q . || { ko "no iPhone on USB"; exit 1; }
SHOTS=0; INSTALL=1
for a in "$@"; do case "$a" in --shots) SHOTS=1;; --no-install) INSTALL=0;; esac; done
if [ $INSTALL = 1 ]; then
  ideviceinstaller install "$APP" > "$OUT/install.log" 2>&1 && ok "installed on the iPhone (iOS $(ideviceinfo -k ProductVersion))" \
    || { cat "$OUT/install.log"; ko "install"; exit 1; }
fi

RUN_ID=$(date +%s)
if [ $SHOTS = 1 ]; then
cat > "$XFER/run.json" <<JSON
{"args": ["-RingsE2E", "shots", "-RingsState", "$RUN_ID", "-RingsSeed", "history", "-RingsReport", "report.json"]}
JSON
else
cat > "$XFER/run.json" <<JSON
{"args": ["-RingsE2E", "all", "-RingsState", "$RUN_ID", "-RingsSeed", "history", "-RingsReport", "report.json"],
 "next": ["-RingsE2E", "persist", "-RingsState", "$RUN_ID", "-RingsReport", "report2.json"]}
JSON
fi
afc "mkdir /Documents" "mkdir /Documents/e2e" "rm /Documents/e2e/report.json" "rm /Documents/e2e/report2.json" \
    "put $XFER/run.json /Documents/e2e/run.json" > "$OUT/afc.log"
afc "ls /Documents/e2e" | grep -q run.json && ok "run configuration copied to the iPhone" || { cat "$OUT/afc.log"; ko "AFC copy"; exit 1; }

wait_report() { # <container path> <local file> <seconds>
  for ((i = 0; i < $3 / 3; i++)); do
    rm -f "$XFER/got"
    afc "get $1 $XFER/got" >/dev/null
    [ -s "$XFER/got" ] && cp "$XFER/got" "$2" && return 0
    sleep 3
  done
  return 1
}
summarize() { /usr/bin/python3 -I -c '
import json,sys
for r in json.load(open(sys.argv[1])):
    bad=[c for c in r["checks"] if c.startswith("✗")]
    notes=[c for c in r["checks"] if c.startswith("·")]
    print(("PASS " if r["passed"] else "FAIL ")+r["name"]+" ("+str(len(r["checks"]))+" checks, "+str(round(r["seconds"]))+" s)"+("" if r["passed"] else ": "+"; ".join(bad))+("" if not notes else "  ["+"; ".join(notes)+"]"))
' "$1"; }
collect() { # <report name> <label> <seconds>
  if wait_report "/Documents/e2e/$1.json" "$OUT/$1.json" "$3"; then
    while IFS= read -r line; do
      case "$line" in PASS*) ok "$2: ${line#PASS }";; FAIL*) ko "$2: ${line#FAIL }";; esac
    done < <(summarize "$OUT/$1.json")
    afc "get /Documents/e2e/$1.log $XFER/$1.log" "get -r /Documents/e2e/shots $XFER/shots" >/dev/null
    cp "$XFER/$1.log" "$OUT/$1.log" 2>/dev/null; mkdir -p "$OUT/shots"; cp -R "$XFER/shots/." "$OUT/shots/" 2>/dev/null
  else
    ko "$2: no report from the iPhone (app not opened, crashed or timed out)"
  fi
}

echo
echo ">>> 1/2  Откройте «Дао-Бой» на iPhone и не трогайте ~2 минуты (если iOS спросит про будильники — разрешите). Приложение закроется само."
collect report "iphone" "${WAIT:-600}"
if [ $SHOTS = 0 ]; then
echo
echo ">>> 2/2  Откройте «Дао-Бой» ещё раз и СРАЗУ заблокируйте экран. На экране блокировки должен идти таймер медитации."
echo "         Через ~40 с зазвонит будильник «Медитация окончена» с гонгом — и в беззвучном режиме, и на нулевой громкости медиа."
echo "         Нажмите «Стоп» (или просто разблокируйте телефон — тест остановит будильник сам); таймер на экране блокировки сменится на «окончена»."
collect report2 "iphone restart" "${WAIT:-600}"
fi
afc "rm /Documents/e2e/run.json" >/dev/null

echo
echo "report, log and screenshots: $OUT"
echo "================ DEVICE E2E: $PASS passed, $FAIL failed ================"
[ $FAIL -eq 0 ]
