#!/usr/bin/env bash
set -euo pipefail
IPA="$1"
unzip -tq "$IPA"
python3 - "$IPA" <<'PY'
import sys, zipfile, plistlib
with zipfile.ZipFile(sys.argv[1]) as ipa:
    names = ipa.namelist()
    root = "Payload/Tinglan.app/"
    assert all(n.startswith("Payload/") and ".." not in n.split("/") for n in names)
    assert not any("_CodeSignature/" in n or "embedded.mobileprovision" in n for n in names)
    info = plistlib.loads(ipa.read(root + "Info.plist"))
    assert info["CFBundleExecutable"] == "Tinglan"
    assert info["CFBundleIdentifier"] == "io.github.xgou85662.Tinglan"
    assert "NSSpeechRecognitionUsageDescription" in info and "NSMicrophoneUsageDescription" in info
    assert ipa.getinfo(root + "Tinglan").external_attr >> 16 & 0o111
    assert ipa.read(root + "Tinglan")[:4] == b"\xcf\xfa\xed\xfe"
    for asset in ("CaptionReader.js", "Assets.car"):
        assert len(ipa.read(root + asset)) > 0
    print("Verified unsigned app", info["CFBundleDisplayName"], info["CFBundleShortVersionString"], info["MinimumOSVersion"])
PY
if command -v lipo >/dev/null; then
  binary="$(mktemp)"
  trap 'rm -f "$binary"' EXIT
  unzip -p "$IPA" Payload/Tinglan.app/Tinglan > "$binary"
  lipo -info "$binary"
  lipo "$binary" -verify_arch arm64
fi
