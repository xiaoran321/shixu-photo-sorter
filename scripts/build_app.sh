#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-1.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-2}"
ARCHS="${ARCHS:-arm64 x86_64}"
APP_NAME="时序"
BUNDLE_NAME="${APP_NAME}.app"
EXECUTABLE_NAME="Shixu"
BUILD_ROOT="${BUILD_ROOT:-$ROOT/.build/release-bundle}"
APP_PATH="${APP_PATH:-$BUILD_ROOT/$BUNDLE_NAME}"
ARCH_DIR="$BUILD_ROOT/architectures"

log() {
    printf '==> %s\n' "$*"
}

rm -rf "$BUILD_ROOT"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources" "$ARCH_DIR"

arch_binaries=()
for arch in $ARCHS; do
    log "Building Shixu for $arch"
    swift build -c release --arch "$arch"
    built_binary="$(swift build -c release --arch "$arch" --show-bin-path)/$EXECUTABLE_NAME"
    copied_binary="$ARCH_DIR/$EXECUTABLE_NAME-$arch"
    cp "$built_binary" "$copied_binary"
    arch_binaries+=("$copied_binary")
done

OUTPUT_BINARY="$APP_PATH/Contents/MacOS/$EXECUTABLE_NAME"
if [ "${#arch_binaries[@]}" -eq 1 ]; then
    cp "${arch_binaries[0]}" "$OUTPUT_BINARY"
else
    lipo -create "${arch_binaries[@]}" -output "$OUTPUT_BINARY"
fi
chmod +x "$OUTPUT_BINARY"

cp "$ROOT/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_PATH/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_PATH/Contents/Info.plist"

log "Signing the app bundle (ad hoc, no Developer ID)"
codesign --force --deep --options runtime --sign - "$APP_PATH"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

log "Built $APP_PATH"
printf 'Architectures: '
lipo -archs "$OUTPUT_BINARY"
du -sh "$APP_PATH"
