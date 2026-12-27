#!/usr/bin/env bash
# Vidar Editor

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
INFO_PLIST="$PROJECT_ROOT/Resources/Info.plist"
APP_NAME="$(/usr/bin/plutil -extract CFBundleName raw -o - "$INFO_PLIST")"
EXECUTABLE_NAME="$(/usr/bin/plutil -extract CFBundleExecutable raw -o - "$INFO_PLIST")"
VERSION="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$INFO_PLIST")"
CONFIGURATION="${CONFIGURATION:-release}"
DIST_DIR="$PROJECT_ROOT/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_SOURCE="$PROJECT_ROOT/Resources/AppIcon-1024.png"
ICONSET_DIR="$PROJECT_ROOT/.build/AppIcon.iconset"
GENERATED_ICON="$PROJECT_ROOT/.build/AppIcon.icns"

cd "$PROJECT_ROOT"

printf 'Building %s %s (%s)...\n' "$APP_NAME" "$VERSION" "$CONFIGURATION"
swift build --configuration "$CONFIGURATION"

BIN_DIR="$(swift build --configuration "$CONFIGURATION" --show-bin-path)"
BINARY="$BIN_DIR/$EXECUTABLE_NAME"

if [[ ! -x "$BINARY" ]]; then
  printf 'ERROR - Build succeeded, but executable was not found at %s\n' "$BINARY" >&2
  exit 1
fi

if [[ ! -f "$ICON_SOURCE" ]]; then
  printf 'ERROR - Application icon source was not found at %s\n' "$ICON_SOURCE" >&2
  exit 1
fi

if ! command -v sips >/dev/null 2>&1 || ! command -v iconutil >/dev/null 2>&1; then
  printf 'ERROR - sips and iconutil are required to create the macOS application icon\n' >&2
  exit 1
fi

rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

create_icon() {
  local size="$1"
  local output="$2"
  sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET_DIR/$output" >/dev/null
}

create_icon 16 icon_16x16.png
create_icon 32 icon_16x16@2x.png
create_icon 32 icon_32x32.png
create_icon 64 icon_32x32@2x.png
create_icon 128 icon_128x128.png
create_icon 256 icon_128x128@2x.png
create_icon 256 icon_256x256.png
create_icon 512 icon_256x256@2x.png
create_icon 512 icon_512x512.png
create_icon 1024 icon_512x512@2x.png
iconutil -c icns "$ICONSET_DIR" -o "$GENERATED_ICON"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BINARY" "$MACOS_DIR/$EXECUTABLE_NAME"
cp "$INFO_PLIST" "$CONTENTS_DIR/Info.plist"
cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon-1024.png"
cp "$GENERATED_ICON" "$RESOURCES_DIR/AppIcon.icns"
chmod 755 "$MACOS_DIR/$EXECUTABLE_NAME"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null
fi

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

printf '\nCreated:\n%s\n\n' "$APP_BUNDLE"
printf 'Launch with:\nopen "%s"\n' "$APP_BUNDLE"
