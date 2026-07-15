#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="WhatCable"
BUNDLE_ID="uk.whatcable.whatcable"
MIN_SYSTEM_VERSION="14.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/.build/run/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"

cd "$ROOT_DIR"

# SwiftPM currently removes this repository's historical lockfile because the
# free manifest has no remote dependencies. Keep a local run from dirtying the
# user's worktree; remove this compatibility shim if the manifest gains a pin.
RESOLVED_BACKUP=""
if [[ -f "$ROOT_DIR/Package.resolved" ]]; then
    RESOLVED_BACKUP="$(mktemp)"
    cp "$ROOT_DIR/Package.resolved" "$RESOLVED_BACKUP"
fi

restore_resolved() {
    if [[ -n "$RESOLVED_BACKUP" && -f "$RESOLVED_BACKUP" ]]; then
        cp "$RESOLVED_BACKUP" "$ROOT_DIR/Package.resolved"
        /bin/rm -f "$RESOLVED_BACKUP"
    fi
}
trap restore_resolved EXIT

/usr/bin/pkill -x "$APP_NAME" >/dev/null 2>&1 || true

swift build --product "$APP_NAME"
BIN_DIR="$(swift build --show-bin-path)"

mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BIN_DIR/$APP_NAME" "$APP_BINARY"
chmod +x "$APP_BINARY"

# Match the repository's release bundle layout. The generated SwiftPM build
# path remains available as the local Bundle.module fallback while this bundle
# is running, and keeping resources under Contents avoids an invalid app seal.
for root_bundle in "$APP_BUNDLE"/WhatCable_*.bundle; do
    [[ -e "$root_bundle" ]] || continue
    /bin/rm -rf "$root_bundle"
done
for resource_bundle in "$BIN_DIR"/WhatCable_*.bundle; do
    [[ -d "$resource_bundle" ]] || continue
    /usr/bin/ditto "$resource_bundle" "$APP_RESOURCES/$(basename "$resource_bundle")"
done
if [[ -f "$ROOT_DIR/scripts/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/scripts/AppIcon.icns" "$APP_RESOURCES/AppIcon.icns"
fi

VERSION="$(awk -F'"' '/^VERSION=/{print $2; exit}' "$ROOT_DIR/scripts/smoke-test.sh")"
BUILD_NUMBER="$(awk -F'"' '/^BUILD_NUMBER=/{print $2; exit}' "$ROOT_DIR/scripts/smoke-test.sh")"
PLIST_STAGING="$(mktemp)"
/usr/bin/plutil -create xml1 "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleExecutable -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleName -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleDisplayName -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundlePackageType -string "APPL" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleShortVersionString -string "$VERSION" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleVersion -string "$BUILD_NUMBER" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleIconFile -string "AppIcon" "$PLIST_STAGING"
/usr/bin/plutil -insert LSMinimumSystemVersion -string "$MIN_SYSTEM_VERSION" "$PLIST_STAGING"
/usr/bin/plutil -insert LSUIElement -bool true "$PLIST_STAGING"
/usr/bin/plutil -insert NSPrincipalClass -string "NSApplication" "$PLIST_STAGING"
mv -f "$PLIST_STAGING" "$INFO_PLIST"

/usr/bin/codesign --force --deep --entitlements "$ROOT_DIR/scripts/WhatCable.entitlements" --sign - "$APP_BUNDLE" >/dev/null

open_app() {
    # The built app defaults to a menu-bar accessory. This launch-only flag
    # makes the local Run action present its popover/window immediately.
    /usr/bin/open -n "$APP_BUNDLE" --args --show-ui
}

case "$MODE" in
    run)
        open_app
        ;;
    --debug|debug)
        lldb -- "$APP_BINARY"
        ;;
    --logs|logs)
        open_app
        /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
        ;;
    --telemetry|telemetry)
        open_app
        /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
        ;;
    --verify|verify)
        open_app
        sleep 2
        /usr/bin/pgrep -x "$APP_NAME" >/dev/null
        ;;
    *)
        echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
        exit 2
        ;;
esac
