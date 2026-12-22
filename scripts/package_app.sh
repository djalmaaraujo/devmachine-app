#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/DevmachineApp.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# One build per architecture, joined by lipo: `swift build --arch a --arch b`
# goes through Xcode's build system, which cannot resolve SwiftTerm's plugin.
ARCHS="${DEVMACHINE_APP_ARCHS:-$(uname -m)}"
SLICES=()
for arch in $ARCHS; do
  build=(swift build -c release --triple "$arch-apple-macosx14.0")
  "${build[@]}"
  BIN="$("${build[@]}" --show-bin-path)"
  SLICES+=("$BIN/DevmachineApp")
done
lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/DevmachineApp"
for arch in $ARCHS; do
  lipo "$APP/Contents/MacOS/DevmachineApp" -verify_arch "$arch"
done
cp Resources/Info.plist "$APP/Contents/Info.plist"
# A local build reports the newest release tag, so the updater compares it
# with the next release instead of the placeholder in Resources/Info.plist.
if [ -z "${DEVMACHINE_APP_VERSION:-}" ]; then
  DEVMACHINE_APP_VERSION="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//' || true)"
fi
if [ -n "${DEVMACHINE_APP_VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $DEVMACHINE_APP_VERSION" \
    "$APP/Contents/Info.plist"
fi
cp wallpaper.jpg "$APP/Contents/Resources/wallpaper.jpg"
cp Resources/wallpapers.json "$APP/Contents/Resources/wallpapers.json"
cp -R Resources/HarnessIcons "$APP/Contents/Resources/HarnessIcons"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
cp -R Resources/Licenses "$APP/Contents/Resources/Licenses"
cp LICENSE "$APP/Contents/Resources/Licenses/Devmachine.txt"
cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/Licenses/THIRD-PARTY-NOTICES.md"

# SwiftPM resource bundles left out of the app are found only on the Mac that
# built it, through the build path baked into the binary.
for bundle in "$BIN"/*.bundle; do
  cp -R "$bundle" "$APP/Contents/Resources/"
done
for name in HighlightSwift_HighlightSwift.bundle SwiftTerm_SwiftTerm.bundle DevmachineApp_DevmachineCore.bundle; do
  if [ ! -d "$APP/Contents/Resources/$name" ]; then
    echo "missing resource bundle: $name" >&2
    exit 1
  fi
done

# icon: PNGs -> iconset -> icns
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
swift scripts/make_icon.swift "$ICONSET"
# rename to the names iconutil expects
mv "$ICONSET/icon_16.png"   "$ICONSET/icon_16x16.png"
mv "$ICONSET/icon_32.png"   "$ICONSET/icon_16x16@2x.png"
cp "$ICONSET/icon_16x16@2x.png" "$ICONSET/icon_32x32.png"
mv "$ICONSET/icon_64.png"   "$ICONSET/icon_32x32@2x.png"
mv "$ICONSET/icon_128.png"  "$ICONSET/icon_128x128.png"
mv "$ICONSET/icon_256.png"  "$ICONSET/icon_128x128@2x.png"
cp "$ICONSET/icon_128x128@2x.png" "$ICONSET/icon_256x256.png"
mv "$ICONSET/icon_512.png"  "$ICONSET/icon_256x256@2x.png"
cp "$ICONSET/icon_256x256@2x.png" "$ICONSET/icon_512x512.png"
mv "$ICONSET/icon_1024.png" "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

chmod 755 "$APP/Contents/MacOS/DevmachineApp"

# zmx keeps local sessions alive after the app quits. It is embedded rather
# than required from the machine, so nothing has to be installed first.
./scripts/fetch_zmx.sh
mkdir -p "$APP/Contents/Resources/zmx"
cp vendor/zmx/zmx "$APP/Contents/Resources/zmx/zmx"
chmod 755 "$APP/Contents/Resources/zmx/zmx"
# The previous zmx, only to reach the sessions it started before this update.
cp vendor/zmx/zmx-legacy "$APP/Contents/Resources/zmx/zmx-legacy"
chmod 755 "$APP/Contents/Resources/zmx/zmx-legacy"

# mosh-client for remote panes, built from source with protobuf linked in,
# so mosh works without Homebrew. The app starts mosh-server itself and
# hands this client the key; the Perl `mosh` wrapper is not needed.
./scripts/fetch_mosh.sh
mkdir -p "$APP/Contents/Helpers"
cp vendor/mosh/mosh-client "$APP/Contents/Helpers/mosh-client"
chmod 755 "$APP/Contents/Helpers/mosh-client"

# Inside out: signing the bundle seals what is already inside it, so a nested
# binary signed afterwards breaks the seal. `-` is an ad-hoc signature, which
# is all a local install needs; notarizing needs a Developer ID identity here.
IDENTITY="${DEVMACHINE_CODESIGN_IDENTITY:--}"
ENTITLEMENTS="Resources/Devmachine.entitlements"

SIGN=(codesign --force --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ]; then
  SIGN+=(--options runtime --timestamp --entitlements "$ENTITLEMENTS")
fi

# Every nested executable/dylib/framework first, then the app that seals them.
# A future embedded binary joins this list before the final "${SIGN[@]}" "$APP" line.
"${SIGN[@]}" "$APP/Contents/Resources/zmx/zmx"
"${SIGN[@]}" "$APP/Contents/Resources/zmx/zmx-legacy"
"${SIGN[@]}" "$APP/Contents/Helpers/mosh-client"
"${SIGN[@]}" "$APP"

codesign --verify --deep --strict --verbose=2 "$APP"

echo "Built: $APP"
