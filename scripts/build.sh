#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/env.sh"
(cd "$ROOT" && xcodegen generate --quiet)
xcodebuild build "${XC_COMMON[@]}" -derivedDataPath "$BUILD/DerivedData" -destination "generic/platform=iOS Simulator" > "$BUILD/logs/build.log" 2>&1
STATUS=$?
grep -E "error:|warning:|\*\* BUILD" "$BUILD/logs/build.log" | sort -u
exit $STATUS
