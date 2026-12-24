#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk macosx --show-sdk-path)
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
# Without an explicit Clang sysroot, SwiftPM can record the deployment target as the SDK.
swift build -c release --sdk "$sdk" -Xswiftc -Xclang-linker -Xswiftc "-isysroot$sdk"
binary="$(swift build -c release --sdk "$sdk" --show-bin-path)/Bottery"
linked_sdk=$(xcrun vtool -show-build "$binary" | awk '$1 == "sdk" { print $2 }')
if [[ "$linked_sdk" != "$sdk_version" ]]; then
    echo "Expected macOS SDK $sdk_version, but Bottery linked against $linked_sdk" >&2
    exit 1
fi

app=dist/Bottery.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Replacing the inode keeps a running copy's signed pages intact.
cp "$binary" "$app/Contents/MacOS/Bottery.next"
mv -f "$app/Contents/MacOS/Bottery.next" "$app/Contents/MacOS/Bottery"
cp assets/Bottery.icns assets/icon.svg assets/Providers/*.svg Distribution/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
version=$(awk '$1 == "MARKETING_VERSION:" {print $2}' project.yml)
build=$(awk '$1 == "CURRENT_PROJECT_VERSION:" {print $2}' project.yml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]]
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bottery</string>
<key>CFBundleIdentifier</key><string>nu.4z.bottery</string>
<key>CFBundleName</key><string>Bottery</string>
<key>CFBundleIconFile</key><string>Bottery</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
</dict></plist>
PLIST
codesign --force --options runtime --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" dist/Bottery.zip
