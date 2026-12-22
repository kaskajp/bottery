#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/icon.sh
xcodegen generate
archive="$PWD/dist/Bottery.xcarchive"
xcodebuild archive -project Bottery.xcodeproj -scheme Bottery \
    -destination 'generic/platform=macOS' -archivePath "$archive" \
    -derivedDataPath "$PWD/.build/DerivedData" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=

app="$archive/Products/Applications/Bottery.app"
codesign --verify --strict "$app"
plutil -lint "$app/Contents/Resources/PrivacyInfo.xcprivacy"
test -s "$app/Contents/Resources/Bottery.icns"
codesign -d --entitlements - --xml "$app" > .build/archive.entitlements
test "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' .build/archive.entitlements)" = true
echo "Local sandboxed archive created at $archive"
