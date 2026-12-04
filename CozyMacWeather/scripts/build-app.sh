#!/bin/bash
# Builds build/CozyMacWeather.app from the SwiftPM release build.
#   scripts/build-app.sh                         # ad-hoc signed, for local testing
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh   # for notarization
#   scripts/build-app.sh --dev                   # the owner's developer version: build/CozyMacWeather Dev.app
#                                                # ("CozyMacWeather Dev", its own app: runs next to the customers' one)
#                                                # (Test Midnight and the other dev tools; never uploaded, no zip)
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--dev" ]]; then
    # Optimized like the release, but with DEBUG on, built apart so it never mixes with the customers' build.
    swift build -c release -Xswiftc -DDEBUG --scratch-path .build-dev
    APP="build/CozyMacWeather Dev.app"
    # Updated in place, never deleted and made anew: the Dock knows a kept app by its folder, and a new folder at
    # the same path showed up as a second Dock icon. The program is swapped in (mv), so a running copy keeps going.
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
    cp .build-dev/release/CozyMacWeather "$APP/Contents/MacOS/.CozyMacWeather.new"
    mv -f "$APP/Contents/MacOS/.CozyMacWeather.new" "$APP/Contents/MacOS/CozyMacWeather"
    cp Support/Info.plist "$APP/Contents/"
    # Its own app, "CozyMacWeather Dev", so it runs next to the customers' version (themes and presets are shared).
    # License links (cozymacweather://) keep opening the customers' version.
    PL="$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.cozymacweather.app.dev" \
        -c "Set :CFBundleName CozyMacWeather Dev" -c "Set :CFBundleDisplayName CozyMacWeather Dev" \
        -c "Delete :CFBundleURLTypes" "$PL"
    cp Support/AppIcon.icns "$APP/Contents/Resources/"
    for d in Sprites Wallpapers Sounds Coupons; do rsync -a --delete "Sources/Resources/$d/" "$APP/Contents/Resources/$d/"; done
    cp Sources/Renderer/Shaders.metal "$APP/Contents/Resources/"
    rm -rf "$APP/Contents/_CodeSignature"
    # Known to macOS by its identifier rather than by this build's hash: permissions such as Screen Recording (Cozy
    # TV) stay granted from one dev build to the next. Only for this private build — the customers' one keeps the
    # build hash, which another app can't pretend to have.
    codesign --force --options runtime --timestamp=none --sign - -r='designated => identifier "com.cozymacweather.app.dev"' "$APP"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" 2>/dev/null || true
    # Each build is signed anew, and the Dock takes a newly signed app for another one: its "recent apps" gained a
    # CozyMacWeather Dev icon per build. The old ones go (the Dock restarts once); the next launch adds just one.
    if defaults read com.apple.dock recent-apps 2>/dev/null | grep -q '"com.cozymacweather.app.dev"'; then
        defaults export com.apple.dock - | python3 -c '
import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
d["recent-apps"] = [a for a in d.get("recent-apps", [])
                    if a.get("tile-data", {}).get("bundle-identifier") != "com.cozymacweather.app.dev"]
sys.stdout.buffer.write(plistlib.dumps(d))' | defaults import com.apple.dock -
        killall Dock 2>/dev/null || true
    fi
    echo "Built $APP (developer version: keep it to yourself, never upload it)"
    exit 0
fi

# Universal (Apple silicon + Intel): each architecture on its own, then joined (a multi-arch SwiftPM build would need
# Xcode's Metal toolchain for the shader file).
swift build -c release --triple arm64-apple-macosx14.0
swift build -c release --triple x86_64-apple-macosx14.0
mkdir -p build
lipo -create .build/arm64-apple-macosx/release/CozyMacWeather .build/x86_64-apple-macosx/release/CozyMacWeather -output build/CozyMacWeather-universal

APP=build/CozyMacWeather.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv build/CozyMacWeather-universal "$APP/Contents/MacOS/CozyMacWeather"
cp Support/Info.plist "$APP/Contents/"
cp Support/AppIcon.icns "$APP/Contents/Resources/"
cp -R Sources/Resources/Sprites Sources/Resources/Wallpapers Sources/Resources/Sounds Sources/Resources/Coupons "$APP/Contents/Resources/"

# Precompile shaders when the Metal toolchain is installed; otherwise ship the source (compiled at launch).
if xcrun -sdk macosx metal -c Sources/Renderer/Shaders.metal -o build/Shaders.air 2>/dev/null \
   && xcrun -sdk macosx metallib build/Shaders.air -o "$APP/Contents/Resources/default.metallib" 2>/dev/null; then
    echo "Shaders: precompiled default.metallib"
else
    cp Sources/Renderer/Shaders.metal "$APP/Contents/Resources/"
    echo "Shaders: bundled source (install with: xcodebuild -downloadComponent MetalToolchain)"
fi
rm -f build/Shaders.air

# Hardened Runtime, no sandbox (direct .dmg distribution).
codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"

# The download for the website: a zip that keeps the bundle intact (build/CozyMacWeather.zip).
rm -f build/CozyMacWeather.zip
ditto -c -k --keepParent "$APP" build/CozyMacWeather.zip
echo "Packed build/CozyMacWeather.zip"
