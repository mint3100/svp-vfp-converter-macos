#!/bin/bash
# Build "SVP-VFP Converter.app" and the svpvfp command-line tool into build/, as universal binaries
# (Apple Silicon + Intel). Needs only the Xcode Command Line Tools (swift, lipo, codesign, hdiutil).
#
#   scripts/build-app.sh          # build/SVP-VFP Converter.app, build/svpvfp
#   scripts/build-app.sh --dmg    # also build/SVP-VFP-Converter-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.0.0"
NAME="SVP-VFP Converter"
ARCHS=(arm64 x86_64)

bins=()
for a in "${ARCHS[@]}"; do
    swift build -c release --arch "$a"
    bins+=("$(swift build -c release --arch "$a" --show-bin-path)")
done

mkdir -p build
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${bins[@]/%//SVPVFPConverter}" -output "$APP/Contents/MacOS/SVPVFPConverter"
lipo -create "${bins[@]/%//svpvfp}" -output build/svpvfp
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>io.github.mint3100.svp-vfp-converter</string>
    <key>CFBundleExecutable</key><string>SVPVFPConverter</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleDevelopmentRegion</key><string>ko</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Synthesizer V Project</string>
            <key>CFBundleTypeExtensions</key><array><string>svp</string></array>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
        </dict>
        <dict>
            <key>CFBundleTypeName</key><string>VOX Factory Project</string>
            <key>CFBundleTypeExtensions</key><array><string>vfp</string></array>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
        </dict>
    </array>
</dict>
</plist>
PLIST

# ad-hoc signature (no Apple Developer ID): macOS runs it, but asks for confirmation the first time a downloaded copy opens
codesign --force --sign - build/svpvfp
codesign --force --deep --sign - "$APP"
echo "built: $APP ($(lipo -archs "$APP/Contents/MacOS/SVPVFPConverter"))"
echo "built: build/svpvfp"

if [[ "${1:-}" == "--dmg" ]]; then
    DMG="build/SVP-VFP-Converter-$VERSION.dmg"
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    cp build/svpvfp "$STAGE/svpvfp"
    ln -s /Applications "$STAGE/Applications"
    cp scripts/dmg-readme.txt "$STAGE/읽어 주세요.txt"
    rm -f "$DMG"
    hdiutil create -volname "$NAME $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
    rm -rf "$STAGE"
    echo "built: $DMG"
fi
