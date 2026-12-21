#!/usr/bin/env bash
set -euo pipefail
ROOT="$RUNNER_TEMP/screens"
mkdir -p "$ROOT"
xcrun simctl list devices available
UDID="$(xcrun simctl list devices available -j | python3 -c '
import sys,json
devices = json.load(sys.stdin)["devices"]
phones = [d for runtime in sorted(devices, reverse=True) if "iOS" in runtime for d in devices[runtime] if d["name"].startswith("iPhone")]
print(next((d["udid"] for d in phones if d["name"] in ("iPhone 16e", "iPhone 17", "iPhone SE (3rd generation)")), phones[0]["udid"]))')"
xcodebuild build -project Tinglan.xcodeproj -scheme Tinglan -configuration Debug \
  -destination "generic/platform=iOS Simulator" -derivedDataPath "$RUNNER_TEMP/sim" \
  ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -quiet
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$RUNNER_TEMP/sim/Build/Products/Debug-iphonesimulator/Tinglan.app"
xcrun simctl launch "$UDID" io.github.xgou85662.Tinglan -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
sleep 6
xcrun simctl io "$UDID" screenshot "$ROOT/Home.png"
xcrun simctl ui "$UDID" appearance dark
sleep 5
xcrun simctl io "$UDID" screenshot "$ROOT/Dark.png"
xcrun simctl terminate "$UDID" io.github.xgou85662.Tinglan
