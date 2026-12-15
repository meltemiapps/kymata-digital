#!/usr/bin/env bash
# Raises the build number, archives and uploads to TestFlight with the Apple ID signed in to Xcode.
# It never submits anything to App Review.
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
OLD=$(sed -nE 's/.*CURRENT_PROJECT_VERSION: "([0-9]+)".*/\1/p' project.yml)
NEW=$((OLD + 1))
sed -i '' "s/CURRENT_PROJECT_VERSION: \"$OLD\"/CURRENT_PROJECT_VERSION: \"$NEW\"/" project.yml
echo "Build $NEW"
python3 tools/strings.py
xcodegen generate --quiet
ARCHIVE="$BUILD/archives/KymataDigital-$NEW.xcarchive"
xcodebuild archive "${XC_COMMON[@]}" -derivedDataPath "$BUILD/DerivedData-archive" -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$ARCHIVE" -allowProvisioningUpdates > "$BUILD/logs/archive.log" 2>&1 \
  || { grep -E "error:" "$BUILD/logs/archive.log"; exit 1; }
grep -E "warning:|\*\* ARCHIVE" "$BUILD/logs/archive.log" | sort -u
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist ExportOptions.plist \
  -exportPath "$BUILD/export" -allowProvisioningUpdates 2>&1 | tee "$BUILD/logs/export.log" | grep -E "error|EXPORT|Upload|Progress" 
