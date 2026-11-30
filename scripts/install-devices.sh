#!/bin/zsh
# Builds, signs (App Store Connect API key, no Xcode login needed) and installs «Дао-Бой» on the paired iPhone and Apple Watch.
# Usage: scripts/install-devices.sh [--no-build]   (--no-build = install the ready build/ as is; env overrides: ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID, IPHONE_ID, WATCH_ID)
set -euo pipefail
cd "$(dirname "$0")/.."

ASC_KEY_PATH=${ASC_KEY_PATH:-$HOME/Downloads/AuthKey_JMU83HTN5M.p8}
ASC_KEY_ID=${ASC_KEY_ID:-JMU83HTN5M}
ASC_ISSUER_ID=${ASC_ISSUER_ID:-cb8372f3-26ba-4fbe-874c-74d20687ad5d}
IPHONE_ID=${IPHONE_ID:-22A33744-1902-4D08-9FE3-9EFCD34F9B30}
WATCH_ID=${WATCH_ID:-9191F0F6-B64F-4D48-ADD0-7D6F5BC64AFA}
BUILD_DIR=${BUILD_DIR:-$PWD/build}
# AlarmKit (the end of a meditation as a system alarm) needs the iOS 26 SDK: Xcode 26.6 sits next to the old 15.2,
# which stays the one xcode-select points at.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode-26.6.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode-26.6.app/Contents/Developer
fi

if [ "${1:-}" != "--no-build" ]; then
  xcodegen generate
  xcodebuild -project Tracker.xcodeproj -target Tracker -configuration Debug SYMROOT="$BUILD_DIR" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
    build | grep -E "error|warning: .*deprecated|BUILD (SUCCEEDED|FAILED)" || true
fi

APP="$BUILD_DIR/Debug-iphoneos/Tracker.app"
[ -d "$APP" ] || { echo "build failed"; exit 1; }

echo "→ iPhone (unlock it)…"
# Xcode 15.2's developer disk image can't be mounted on iOS 27 («Could not support development»), so devicectl
# fails there. Installing over USB through installation_proxy (libimobiledevice) needs no disk image.
IPHONE_UDID=${IPHONE_UDID:-00008120-001E4DCE0210201E}
if command -v ideviceinstaller >/dev/null && idevice_id -l 2>/dev/null | grep -q "$IPHONE_UDID"; then
  ideviceinstaller -u "$IPHONE_UDID" install "$APP"
else
  xcrun devicectl device install app --device "$IPHONE_ID" "$APP"
fi
echo "→ Apple Watch (Developer Mode on, watch unlocked)…"
xcrun devicectl device install app --device "$WATCH_ID" "$APP/Watch/TrackerWatch.app" || \
  echo "Watch install failed — включите на часах «Режим разработчика» или установите из приложения Watch на iPhone (Доступные приложения → Дао-Бой)."
