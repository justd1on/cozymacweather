#!/bin/bash
# Builds build/CozyMacWeather.app from the SwiftPM release build.
#   scripts/build-app.sh                         # ad-hoc signed, for local testing
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh   # for notarization
set -euo pipefail
cd "$(dirname "$0")/.."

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
