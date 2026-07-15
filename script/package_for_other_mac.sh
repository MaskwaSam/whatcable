#!/usr/bin/env bash
set -euo pipefail

APP_NAME="WhatCable"
BUNDLE_ID="uk.whatcable.whatcable"
MIN_OS="14.0"
CLI_PRODUCT="whatcable-cli"
CLI_NAME="whatcable"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
PLUGINS_DIR="$CONTENTS_DIR/PlugIns"
TRANSFER_DIR="$DIST_DIR/$APP_NAME-for-Other-Mac"
TRANSFER_ZIP="$DIST_DIR/$APP_NAME-for-Other-Mac.zip"
CHECKSUM_FILE="$TRANSFER_ZIP.sha256"

VERSION="$(awk -F'"' '/^VERSION=/{print $2; exit}' "$ROOT_DIR/scripts/smoke-test.sh")"
BUILD_NUMBER="$(awk -F'"' '/^BUILD_NUMBER=/{print $2; exit}' "$ROOT_DIR/scripts/smoke-test.sh")"
DEVELOPER_ID="${DEVELOPER_ID:-}"

cd "$ROOT_DIR"

# SwiftPM removes this historical lockfile because the local/free manifest has
# no remote dependencies. Preserve it so packaging does not dirty the checkout.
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

echo "==> Running the local cable history, quality, and tag tests"
swift test --filter 'WhatCableCoreTests\.(CableHistoryTests|CableQualityAssessmentTests|CableTagProjectTests)'

echo "==> Building universal release binaries (Apple Silicon + Intel)"
swift build -c release --product "$APP_NAME" --arch arm64 --arch x86_64
swift build -c release --product "$CLI_PRODUCT" --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --product "$APP_NAME" --arch arm64 --arch x86_64 --show-bin-path)"

INCLUDE_WIDGET=0
echo "==> Checking whether the optional widget extension can be built"
if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate --quiet
    INCLUDE_WIDGET=1
elif [[ -d "$ROOT_DIR/WhatCableWidget.xcodeproj" ]]; then
    INCLUDE_WIDGET=1
else
    echo "    xcodegen is not installed; packaging the complete menu-bar app without the optional widget."
fi

WIDGET_SOURCE=""
if [[ "$INCLUDE_WIDGET" -eq 1 ]]; then
    echo "==> Building the universal widget extension"
    xcodebuild build \
        -project WhatCableWidget.xcodeproj \
        -scheme WhatCableWidget \
        -configuration Release \
        -destination 'platform=macOS' \
        CODE_SIGNING_ALLOWED=NO \
        ARCHS="arm64 x86_64" \
        ONLY_ACTIVE_ARCH=NO \
        MARKETING_VERSION="$VERSION" \
        CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
        -quiet

    WIDGET_BUILD_DIR="$(xcodebuild -project WhatCableWidget.xcodeproj -scheme WhatCableWidget -configuration Release -showBuildSettings 2>/dev/null | awk '/ BUILD_DIR = /{print $3; exit}')"
    WIDGET_SOURCE="$WIDGET_BUILD_DIR/Release/WhatCableWidget.appex"
    if [[ ! -d "$WIDGET_SOURCE" ]]; then
        echo "ERROR: Widget build product not found at $WIDGET_SOURCE" >&2
        exit 1
    fi
fi

echo "==> Assembling $APP_NAME.app"
/bin/rm -rf "$DIST_DIR"
mkdir -p "$MACOS_DIR" "$HELPERS_DIR" "$RESOURCES_DIR" "$PLUGINS_DIR"
cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
cp "$BIN_DIR/$CLI_PRODUCT" "$HELPERS_DIR/$CLI_NAME"
if [[ "$INCLUDE_WIDGET" -eq 1 ]]; then
    /usr/bin/ditto "$WIDGET_SOURCE" "$PLUGINS_DIR/WhatCableWidget.appex"
fi

# Copy SwiftPM's processed resource bundles exactly as built. This includes the
# local cable database, localisations, and the offline FreeCAD tag generator.
RESOURCE_COUNT=0
for resource_bundle in "$BIN_DIR"/WhatCable_*.bundle; do
    [[ -d "$resource_bundle" ]] || continue
    /usr/bin/ditto "$resource_bundle" "$RESOURCES_DIR/$(basename "$resource_bundle")"
    RESOURCE_COUNT=$((RESOURCE_COUNT + 1))
done
if [[ "$RESOURCE_COUNT" -lt 2 ]]; then
    echo "ERROR: Expected both WhatCable SwiftPM resource bundles in $BIN_DIR" >&2
    exit 1
fi

# Root-level locale markers let macOS select the strings inside the SwiftPM
# resource bundles.
for lproj in "$ROOT_DIR"/Sources/WhatCable/Resources/*.lproj; do
    [[ -d "$lproj" ]] || continue
    mkdir -p "$RESOURCES_DIR/$(basename "$lproj")"
done
cp "$ROOT_DIR/scripts/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

PLIST_STAGING="$(mktemp)"
/usr/bin/plutil -create xml1 "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleDevelopmentRegion -string en "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleExecutable -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleName -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleDisplayName -string "$APP_NAME" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundlePackageType -string APPL "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleShortVersionString -string "$VERSION" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleVersion -string "$BUILD_NUMBER" "$PLIST_STAGING"
/usr/bin/plutil -insert CFBundleIconFile -string AppIcon "$PLIST_STAGING"
/usr/bin/plutil -insert LSApplicationCategoryType -string public.app-category.utilities "$PLIST_STAGING"
/usr/bin/plutil -insert LSMinimumSystemVersion -string "$MIN_OS" "$PLIST_STAGING"
/usr/bin/plutil -insert LSUIElement -bool true "$PLIST_STAGING"
/usr/bin/plutil -insert NSHighResolutionCapable -bool true "$PLIST_STAGING"
mv -f "$PLIST_STAGING" "$CONTENTS_DIR/Info.plist"
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

find "$APP_DIR" -name '._*' -delete 2>/dev/null || true
find "$APP_DIR" -name '.DS_Store' -delete 2>/dev/null || true

if [[ -n "$DEVELOPER_ID" ]]; then
    echo "==> Signing with Developer ID: $DEVELOPER_ID"
    /usr/bin/codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$HELPERS_DIR/$CLI_NAME"
    if [[ "$INCLUDE_WIDGET" -eq 1 ]]; then
        /usr/bin/codesign --force --options runtime --timestamp \
            --entitlements "$ROOT_DIR/scripts/WhatCableWidget.entitlements" \
            --sign "$DEVELOPER_ID" "$PLUGINS_DIR/WhatCableWidget.appex"
        /usr/bin/codesign --force --options runtime --timestamp \
            --entitlements "$ROOT_DIR/scripts/WhatCable.entitlements" \
            --sign "$DEVELOPER_ID" "$APP_DIR"
    else
        /usr/bin/codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP_DIR"
    fi
else
    echo "==> Ad-hoc signing for transfer to a personal Mac"
    /usr/bin/codesign --force --sign - "$HELPERS_DIR/$CLI_NAME"
    if [[ "$INCLUDE_WIDGET" -eq 1 ]]; then
        /usr/bin/codesign --force \
            --entitlements "$ROOT_DIR/scripts/WhatCableWidget.entitlements" \
            --sign - "$PLUGINS_DIR/WhatCableWidget.appex"
        /usr/bin/codesign --force \
            --entitlements "$ROOT_DIR/scripts/WhatCable.entitlements" \
            --sign - "$APP_DIR"
    else
        /usr/bin/codesign --force --sign - "$APP_DIR"
    fi
fi

echo "==> Verifying bundle, signatures, architectures, and embedded resources"
/usr/bin/plutil -lint "$CONTENTS_DIR/Info.plist"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_DIR"
BINARIES=("$MACOS_DIR/$APP_NAME" "$HELPERS_DIR/$CLI_NAME")
if [[ "$INCLUDE_WIDGET" -eq 1 ]]; then
    BINARIES+=("$PLUGINS_DIR/WhatCableWidget.appex/Contents/MacOS/WhatCableWidget")
fi
for binary in "${BINARIES[@]}"; do
    ARCHES="$(/usr/bin/lipo -archs "$binary")"
    if [[ "$ARCHES" != *arm64* || "$ARCHES" != *x86_64* ]]; then
        echo "ERROR: $binary is not universal: $ARCHES" >&2
        exit 1
    fi
    echo "    $(basename "$binary"): $ARCHES"
done

CLI_VERSION="$("$HELPERS_DIR/$CLI_NAME" --version 2>&1 | tr -d '[:space:]')"
if [[ "$CLI_VERSION" != "$VERSION" ]]; then
    echo "ERROR: Embedded CLI reports $CLI_VERSION; expected $VERSION" >&2
    exit 1
fi
"$HELPERS_DIR/$CLI_NAME" --json >/dev/null

echo "==> Creating the transfer ZIP"
mkdir -p "$TRANSFER_DIR"
/usr/bin/ditto "$APP_DIR" "$TRANSFER_DIR/$APP_NAME.app"
cat > "$TRANSFER_DIR/INSTALL ON ANOTHER MAC.txt" <<INSTRUCTIONS
WhatCable $VERSION for macOS $MIN_OS or newer

1. Copy WhatCable.app to the Applications folder.
2. On first launch, Control-click WhatCable.app and choose Open.
3. If macOS still blocks it, open System Settings > Privacy & Security,
   find the WhatCable message, and click Open Anyway.

This personal transfer build is ad-hoc signed because no Apple Developer ID
certificate was available when it was built. The extra first-launch approval
is expected. The app runs locally and has no subscription requirement.
INSTRUCTIONS

(cd "$DIST_DIR" && /usr/bin/ditto --norsrc -c -k --keepParent "$(basename "$TRANSFER_DIR")" "$(basename "$TRANSFER_ZIP")")
/usr/bin/shasum -a 256 "$TRANSFER_ZIP" > "$CHECKSUM_FILE"

echo "==> Extracting into a fresh directory and launching from there"
VERIFY_DIR="$(mktemp -d)"
cleanup_verify() {
    /bin/rm -rf "$VERIFY_DIR"
    restore_resolved
}
trap cleanup_verify EXIT
/usr/bin/ditto -x -k "$TRANSFER_ZIP" "$VERIFY_DIR"
EXTRACTED_APP="$VERIFY_DIR/$APP_NAME-for-Other-Mac/$APP_NAME.app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$EXTRACTED_APP"

(cd /tmp && "$EXTRACTED_APP/Contents/MacOS/$APP_NAME" --show-ui >/tmp/whatcable-transfer-smoke.log 2>&1) &
SMOKE_PID=$!
sleep 2
if ! kill -0 "$SMOKE_PID" 2>/dev/null; then
    echo "ERROR: Extracted app exited during its launch test." >&2
    sed -n '1,120p' /tmp/whatcable-transfer-smoke.log >&2 || true
    exit 1
fi
kill "$SMOKE_PID" 2>/dev/null || true
wait "$SMOKE_PID" 2>/dev/null || true

echo
echo "Done. Transfer this file to the other Mac:"
echo "  $TRANSFER_ZIP"
echo "Checksum:"
awk '{print "  " $1}' "$CHECKSUM_FILE"
