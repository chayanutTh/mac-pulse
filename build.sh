#!/bin/bash
# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
# Builds dist/Mac Pulse.app (release, ad-hoc signed)
set -euo pipefail
cd "$(dirname "$0")"
# Where problem reports go. Until REPORT_LIVE is yes the address stays out of the app, which then offers Copy, not Send.
REPORT_URL="${REPORT_URL:-https://report.nutechx.tech/v1/reports}"
REPORT_LIVE="${REPORT_LIVE:-no}"
if [[ ! "$REPORT_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/v1/reports$ ]]; then
  echo "REPORT_URL must look like https://your.host/v1/reports" >&2; exit 1
fi
[[ "$REPORT_LIVE" == yes ]] || REPORT_URL=""
# Donation pages. Each service stays out of the app entirely while its address is empty.
KOFI_URL="${KOFI_URL:-}"
BUYMEACOFFEE_URL="${BUYMEACOFFEE_URL:-}"
for U in "$KOFI_URL" "$BUYMEACOFFEE_URL"; do
  if [[ -n "$U" && ! "$U" =~ ^https://[A-Za-z0-9.-]+/[^[:space:]]+$ ]]; then echo "Donation pages must be full https addresses" >&2; exit 1; fi
done
OUT="${OUT:-dist}"; APP="$OUT/Mac Pulse.app"; TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Simulated data is for checking layouts during development only and must never reach dist
if [[ "${SWIFT_FLAGS:-}" == *SIMULATE* && "$OUT" == dist* ]]; then echo "SIMULATE is not allowed in dist. Set OUT to another folder." >&2; exit 1; fi

PIDS=()
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -whole-module-optimization -swift-version 5 -target $ARCH-apple-macosx13.0 ${SWIFT_FLAGS:-} \
    Sources/*.swift Sources/Languages/*.swift -o "$TMP/MacPulse-$ARCH" &
  PIDS+=($!)
done
xcrun swiftc -swift-version 5 Tools/icon.swift -o "$TMP/icon"
"$TMP/icon" "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$TMP/AppIcon.icns"
for P in "${PIDS[@]}"; do wait "$P"; done
lipo -create "$TMP/MacPulse-arm64" "$TMP/MacPulse-x86_64" -output "$TMP/MacPulse"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$TMP/MacPulse" "$APP/Contents/MacOS/MacPulse"
cp "$TMP/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp Info.plist "$APP/Contents/Info.plist"
plutil -insert MPReportURL -string "$REPORT_URL" "$APP/Contents/Info.plist"
plutil -insert MPKofiURL -string "$KOFI_URL" "$APP/Contents/Info.plist"
plutil -insert MPBuyMeACoffeeURL -string "$BUYMEACOFFEE_URL" "$APP/Contents/Info.plist"
codesign --force --sign - --options runtime "$APP"
codesign --verify --strict "$APP"
echo "Done: $PWD/$APP"
