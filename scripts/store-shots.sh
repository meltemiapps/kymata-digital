#!/usr/bin/env bash
# Runs every test on one simulator, waiting while another project's tests run, then saves the
# screenshots the UI tests take to build/store-<simulator>. Usage: scripts/store-shots.sh "iPhone 17 Pro"
cd "$(dirname "$0")/.."; SIM="${1:-iPhone 17 Pro}"; S="${SIM//[^A-Za-z0-9]/-}"
others() { pgrep -fl "^/Applications/Xcode.*/xcodebuild test" | grep -v KymataDigital | grep -q xcodebuild; }
n=0; while [ $n -lt 6 ]; do if others; then n=0; else n=$((n+1)); fi; sleep 10; done
osascript -e "set volume output volume 0 with output muted"
scripts/test.sh "$SIM"; STATUS=$?
grep -E "Test Case.*failed" "build/logs/test-$S.log" | cut -c1-200
OUT="build/store-$S"; rm -rf "$OUT" build/attach
xcrun xcresulttool export attachments --path "build/results-$S.xcresult" --output-path build/attach >/dev/null
python3 - "$OUT" <<'P'
import json, os, sys
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
for t in json.load(open('build/attach/manifest.json')):
    for a in t['attachments']:
        n = a['suggestedHumanReadableName']
        if n.endswith('.png') and '_0_' in n: os.replace('build/attach/' + a['exportedFileName'], f"{out}/{n.split('_0_')[0]}.png")
P
rm -rf build/attach; ls "$OUT" | wc -l
exit $STATUS
