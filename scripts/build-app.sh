#!/bin/bash
# Usage: scripts/build-app.sh [output folder]
# Builds a Release app and signs it. Set MEDIS_IDENTITY to use another certificate, or "-" for a local build.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/.local/build}"
derived="${MEDIS_DERIVED_DATA:-$root/.derived}"
identity="${MEDIS_IDENTITY:-Developer ID Application: Optimal Life Technologies, Inc (6Q29HJZ4AG)}"

cd "$root"
[ -d Medis.xcworkspace ] || tuist generate --no-open
xcodebuild build -quiet -workspace Medis.xcworkspace -scheme Medis -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  -skipMacroValidation CODE_SIGNING_ALLOWED=NO

mkdir -p "$output"
rm -rf "$output/Medis.app"
ditto "$derived/Build/Products/Release/Medis.app" "$output/Medis.app"

timestamp=--timestamp
[ "$identity" = "-" ] && timestamp=--timestamp=none
codesign --force --options runtime $timestamp --entitlements Medis/Medis.entitlements --sign "$identity" "$output/Medis.app"
codesign --verify --strict "$output/Medis.app"
echo "$output/Medis.app"
