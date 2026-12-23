#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
archive="$PWD/dist/Bottery.xcarchive"
xcodebuild archive -project Bottery.xcodeproj -scheme Bottery \
    -destination 'generic/platform=macOS' -archivePath "$archive" \
    -derivedDataPath "$PWD/.build/DerivedData" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=

app="$archive/Products/Applications/Bottery.app"
codesign --verify --strict "$app"
plutil -lint "$app/Contents/Resources/PrivacyInfo.xcprivacy"
cmp assets/Bottery.icns "$app/Contents/Resources/Bottery.icns"
for logo in assets/icon.svg assets/Providers/*.svg; do
    cmp "$logo" "$app/Contents/Resources/${logo##*/}"
done
codesign -d --entitlements - --xml "$app" > .build/archive.entitlements
for capability in app-sandbox files.user-selected.read-only; do
    test "$(/usr/libexec/PlistBuddy -c "Print :com.apple.security.$capability" .build/archive.entitlements)" = true
done
echo "Local sandboxed archive created at $archive"
