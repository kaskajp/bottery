#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app=dist/Bottery.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Replacing the inode keeps a running copy's signed pages intact.
cp "$(swift build -c release --show-bin-path)/Bottery" "$app/Contents/MacOS/Bottery.next"
mv -f "$app/Contents/MacOS/Bottery.next" "$app/Contents/MacOS/Bottery"
cp assets/Bottery.icns Distribution/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bottery</string>
<key>CFBundleIdentifier</key><string>nu.4z.bottery</string>
<key>CFBundleName</key><string>Bottery</string>
<key>CFBundleIconFile</key><string>Bottery</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign --force --options runtime --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" dist/Bottery.zip
