#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

sparkle=.build/Sparkle
mkdir -p "$sparkle"
curl --fail --location --silent --show-error \
    https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz \
    -o "$sparkle/release.tar.xz"
echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $sparkle/release.tar.xz" | shasum -a 256 -c -
tar xf "$sparkle/release.tar.xz" -C "$sparkle" ./Sparkle.framework ./bin ./LICENSE
mv "$sparkle/LICENSE" "$sparkle/Sparkle-LICENSE.txt"

xcodegen generate --spec direct.yml
archive="$PWD/dist/Bottery-direct.xcarchive"
xcodebuild archive -project Bottery.xcodeproj -scheme Bottery \
    -destination 'generic/platform=macOS' -archivePath "$archive" \
    -derivedDataPath "$PWD/.build/Direct" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=

app="$archive/Products/Applications/Bottery.app"
codesign --verify --deep --strict "$app"
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Bottery" -verify_arch "$arch"
    lipo "$app/Contents/Frameworks/Sparkle.framework/Sparkle" -verify_arch "$arch"
done
test "$(plutil -extract SURequireSignedFeed raw "$app/Contents/Info.plist")" = true
test "$(plutil -extract SUVerifyUpdateBeforeExtraction raw "$app/Contents/Info.plist")" = true
test "$(plutil -extract SURequireFeedBundleIdentifier raw "$app/Contents/Info.plist")" = true
test -s "$app/Contents/Resources/Sparkle-LICENSE.txt"
plutil -extract SUFeedURL raw "$app/Contents/Info.plist"
echo "Direct download archive created at $archive"
