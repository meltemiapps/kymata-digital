#!/usr/bin/env bash
# Runs the unit and UI tests on one simulator: scripts/test.sh "iPhone 17 Pro" [extra xcodebuild arguments]
set -uo pipefail
source "$(dirname "$0")/env.sh"
SIM="${1:-iPhone 17 Pro}"; shift || true
LOG="$BUILD/logs/test-${SIM//[^A-Za-z0-9]/-}.log"
RESULT="$BUILD/results-${SIM//[^A-Za-z0-9]/-}.xcresult"; rm -rf "$RESULT"
(cd "$ROOT" && xcodegen generate --quiet)
xcodebuild test "${XC_COMMON[@]}" -derivedDataPath "$BUILD/DerivedData" -destination "platform=iOS Simulator,name=$SIM" \
  -resultBundlePath "$RESULT" "$@" > "$LOG" 2>&1
STATUS=$?
grep -E "error:|warning:|\*\* TEST|Test run with|Executed .* tests?|Failing|✘" "$LOG" | sort -u
exit $STATUS
