#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-1.3.0}"
APP_PATH="${APP_PATH:-$ROOT/.build/release-bundle/时序.app}"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
WORK_ROOT="${WORK_ROOT:-$ROOT/.build/dmg}"
VOLUME_NAME="时序 $VERSION"
STAGE_DIR="$WORK_ROOT/stage"
MOUNT_DIR="$WORK_ROOT/mount"

log() {
    printf '==> %s\n' "$*"
}

if [ ! -d "$APP_PATH" ]; then
    log "App bundle not found; building it first"
    VERSION="$VERSION" "$ROOT/scripts/build_app.sh"
fi

ARCH_LIST="$(lipo -archs "$APP_PATH/Contents/MacOS/Shixu")"
if printf '%s\n' "$ARCH_LIST" | grep -qw arm64 && printf '%s\n' "$ARCH_LIST" | grep -qw x86_64; then
    ARCH_LABEL="universal"
else
    ARCH_LABEL="$(printf '%s' "$ARCH_LIST" | tr ' ' '-')"
fi
DMG_NAME="${DMG_NAME:-Shixu-$VERSION-macOS-$ARCH_LABEL.dmg}"
DMG_PATH="$DIST_DIR/$DMG_NAME"

rm -rf "$WORK_ROOT"
mkdir -p "$STAGE_DIR" "$MOUNT_DIR" "$DIST_DIR"
trap 'if mount | grep -Fq "on $MOUNT_DIR "; then hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true; fi' EXIT

ditto "$APP_PATH" "$STAGE_DIR/时序.app"
ln -s /Applications "$STAGE_DIR/Applications"
cp "$ROOT/Resources/README-DMG.txt" "$STAGE_DIR/使用说明.txt"

rm -f "$DMG_PATH" "$DMG_PATH.sha256"
log "Creating $DMG_PATH"
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    -fs HFS+ \
    "$DMG_PATH"

hdiutil verify "$DMG_PATH"

log "Mounting the finished image for verification"
hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$MOUNT_DIR" >/dev/null

test -d "$MOUNT_DIR/时序.app/Contents/MacOS"
test -x "$MOUNT_DIR/时序.app/Contents/MacOS/Shixu"
test -L "$MOUNT_DIR/Applications"
test "$(readlink "$MOUNT_DIR/Applications")" = "/Applications"
test -f "$MOUNT_DIR/使用说明.txt"
codesign --verify --deep --strict --verbose=2 "$MOUNT_DIR/时序.app"
printf 'Architectures in the DMG: '
lipo -archs "$MOUNT_DIR/时序.app/Contents/MacOS/Shixu"

hdiutil detach "$MOUNT_DIR" >/dev/null

(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256"
)

log "DMG verified: $DMG_PATH"
ls -lh "$DMG_PATH" "$DMG_PATH.sha256"
cat "$DMG_PATH.sha256"
