#!/bin/zsh
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd /Users/yangminjie/build/oneday-app

# Prefer iPhone 17 if available, else first available iPhone
DEVICE_ID="$(xcrun simctl list devices available | awk -F '[()]' '/iPhone/ && /Shutdown|Booted/ {print $2; exit}')"
if [[ -z "${DEVICE_ID:-}" ]]; then
  echo "No iPhone simulator found" >&2
  xcrun simctl list devices available >&2 || true
  exit 1
fi
echo "Using device: $DEVICE_ID"
xcrun simctl boot "$DEVICE_ID" 2>/dev/null || true
open -a "$DEVELOPER_DIR/Applications/Simulator.app" || open -a Simulator || true

echo "Building OneDayApp..."
xcodebuild \
  -workspace OneDay.xcworkspace \
  -scheme OneDayApp \
  -configuration Debug \
  -destination "id=$DEVICE_ID" \
  -derivedDataPath /Users/yangminjie/build/oneday-app/.derivedData \
  build | tee /tmp/oneday-welcome-build.log | rg -e 'error:|warning:.*ConnectView|BUILD SUCCEEDED|BUILD FAILED' || true

if ! rg -q 'BUILD SUCCEEDED' /tmp/oneday-welcome-build.log; then
  echo "Build failed" >&2
  rg -e 'error:' /tmp/oneday-welcome-build.log | head -40 >&2 || true
  exit 1
fi

APP="$(find /Users/yangminjie/build/oneday-app/.derivedData/Build/Products/Debug-iphonesimulator -name 'OneDayApp.app' -maxdepth 2 | head -1)"
if [[ -z "$APP" ]]; then
  echo "App product not found" >&2
  exit 1
fi
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
echo "Installing $APP ($BUNDLE_ID)"
xcrun simctl uninstall "$DEVICE_ID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install "$DEVICE_ID" "$APP"
# Fresh connect welcome path
xcrun simctl terminate "$DEVICE_ID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" -odDemoConnect -AppleLanguages "(zh-Hans)"
echo "Launched $BUNDLE_ID on $DEVICE_ID"
